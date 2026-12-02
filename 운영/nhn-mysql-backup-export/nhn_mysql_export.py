#!/usr/bin/env python3
"""Export the latest completed FULL automatic RDS for MySQL backup on NHN Cloud Gov KR1."""

import argparse
import base64
import fcntl
import json
import os
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime
from pathlib import Path

RDS = "https://kr1-rds-mysql.api.gov-nhncloudservice.com"
OAUTH = "https://oauth.api.gov-nhncloudservice.com/oauth2/token/create"
IDENTITY = "https://api-identity-infrastructure.gov-nhncloudservice.com/v2.0/tokens"
FAILED = {
    "FAILED", "ERROR", "COMPLETED_WITH_ERROR", "CANCELED", "INTERRUPTED",
    "FAIL_TO_READY", "FAIL_TO_REGISTER", "CANNOT_PROGRESS", "DELETED",
}


def api(url, headers=None, method="GET", body=None):
    data = None if body is None else (
        body if isinstance(body, bytes) else json.dumps(body).encode()
    )
    request = urllib.request.Request(url, data=data, headers=headers or {}, method=method)

    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            raw = response.read()
            result = json.loads(raw) if raw else []
    except urllib.error.HTTPError as exc:
        raise RuntimeError(f"HTTP {exc.code}: {method} {url.split('?')[0]}") from exc

    if isinstance(result, dict) and result.get("header", {}).get("isSuccessful") is False:
        raise RuntimeError(f"RDS API error: {result['header'].get('resultCode')}")
    return result


def save_state(path, state):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as file:
        temporary_path = Path(file.name)
        try:
            json.dump(state, file)
            file.flush()
            os.fsync(file.fileno())
            os.replace(temporary_path, path)
        finally:
            if temporary_path.exists():
                temporary_path.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", required=True)
    args = parser.parse_args()

    config_path = Path(args.config).expanduser().resolve()
    if config_path.stat().st_mode & 0o077:
        raise RuntimeError("Run chmod 600 on the config file")

    cfg = json.loads(config_path.read_text())
    state_path = config_path.with_suffix(".state.json")

    with open(config_path.with_suffix(".lock"), "a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise RuntimeError("Another export run is still active") from exc

        state = json.loads(state_path.read_text()) if state_path.exists() else {}
        state.setdefault("completed", [])
        state.setdefault("pending", None)

        # RDS for MySQL API 인증에 사용할 User Access Key 토큰을 발급한다.
        key_pair = f"{cfg['user_access_key_id']}:{cfg['secret_access_key']}"
        basic = base64.b64encode(key_pair.encode()).decode()
        token = api(
            OAUTH,
            {
                "Authorization": "Basic " + basic,
                "Content-Type": "application/x-www-form-urlencoded",
            },
            "POST",
            b"grant_type=client_credentials",
        )["access_token"]

        headers = {
            "X-TC-APP-KEY": cfg["rds_appkey"],
            "X-NHN-AUTHORIZATION": "Bearer " + token,
            "Content-Type": "application/json",
        }

        def rds(path, method="GET", body=None):
            return api(RDS + path, headers, method, body)

        def verify_object(path):
            # Object Storage 조회에 사용할 IaaS 토큰을 별도로 발급한다.
            auth = api(
                IDENTITY,
                {"Content-Type": "application/json"},
                "POST",
                {
                    "auth": {
                        "tenantId": cfg["storage_tenant_id"],
                        "passwordCredentials": {
                            "username": cfg["storage_username"],
                            "password": cfg["storage_api_password"],
                        },
                    },
                },
            )["access"]

            endpoint = next(
                (
                    item["publicURL"]
                    for service in auth["serviceCatalog"]
                    if service["type"] == "object-store"
                    for item in service["endpoints"]
                    if item["region"] == "KR1"
                ),
                None,
            )
            if not endpoint:
                raise RuntimeError("KR1 Object Storage endpoint not found in the service catalog")

            container = urllib.parse.quote(cfg["storage_container"], safe="")
            query = urllib.parse.urlencode({"prefix": path, "format": "json"})
            objects = api(
                f"{endpoint.rstrip('/')}/{container}?{query}",
                {"X-Auth-Token": auth["token"]["id"]},
            )

            if not any(
                obj.get("name", "").startswith(path) and obj.get("bytes", 0) > 0
                for obj in objects
            ):
                raise RuntimeError(f"No nonempty Object Storage object found under {path}")

        def finish_pending():
            pending = state["pending"]
            if not pending:
                return

            job_id = pending["jobId"]
            backup_id = pending["backupId"]
            print(f"Checking job {job_id} for backup {backup_id}", flush=True)

            deadline = time.monotonic() + 7200
            while time.monotonic() < deadline:
                status = rds(f"/v4.0/jobs/{job_id}")["jobStatus"]

                if status == "COMPLETED":
                    verify_object(pending["objectPath"])
                    state["completed"].append(backup_id)
                    state["pending"] = None
                    save_state(state_path, state)
                    print(f"Verified Object Storage object for {backup_id}", flush=True)
                    return

                if status in FAILED:
                    state["pending"] = None
                    save_state(state_path, state)
                    raise RuntimeError(f"Export job {job_id} ended with {status}")

                time.sleep(30)

            raise RuntimeError(f"Job {job_id} is still pending; rerun to resume checking it")

        # 이전에 요청한 내보내기가 있다면 새 작업을 만들기 전에 결과를 확인한다.
        finish_pending()

        backups = []
        page = 1
        while True:
            query = urllib.parse.urlencode({
                "dbInstanceId": cfg["db_instance_id"],
                "backupType": "AUTO",
                "page": page,
                "size": 100,
            })
            response = rds("/v4.0/backups?" + query)
            items = response["backups"]
            backups.extend(items)
            if not items or len(backups) >= response["totalCounts"]:
                break
            page += 1

        # MySQL 백업 목록에는 백업 방식이 없으므로 단건 조회로 FULL을 확인한다.
        completed = [item for item in backups if item["backupStatus"] == "COMPLETED"]
        completed.sort(
            key=lambda item: datetime.fromisoformat(item["createdYmdt"].replace("Z", "+00:00")),
            reverse=True,
        )

        prefix = cfg.get("storage_prefix", "mysql-rds").strip("/")
        for item in completed:
            backup_id = item["backupId"]
            detail = rds(f"/v4.0/backups/{backup_id}")["backup"]
            if detail["backupMethodType"] != "FULL":
                continue

            if backup_id in state["completed"]:
                print(f"Latest completed FULL automatic backup already exported: {backup_id}")
                return

            path = f"{prefix}/{backup_id}" if prefix else backup_id
            body = {
                "tenantId": cfg["storage_tenant_id"],
                "username": cfg["storage_username"],
                "password": cfg["storage_api_password"],
                "targetContainer": cfg["storage_container"],
                "objectPath": path,
            }
            job_id = rds(f"/v4.0/backups/{backup_id}/export", "POST", body)["jobId"]
            state["pending"] = {"backupId": backup_id, "jobId": job_id, "objectPath": path}
            save_state(state_path, state)

            print(f"Started export: backup={backup_id}, job={job_id}", flush=True)
            finish_pending()
            return

        print("No completed FULL automatic backup found")


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print("ERROR:", error, file=sys.stderr)
        sys.exit(1)
