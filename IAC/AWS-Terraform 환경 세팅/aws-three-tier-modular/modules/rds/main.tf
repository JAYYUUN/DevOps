resource "aws_db_subnet_group" "this" {
  name_prefix = "${var.name}-"
  subnet_ids  = var.subnet_ids
}

resource "aws_db_instance" "this" {
  identifier_prefix           = "${var.name}-"
  engine                      = "mysql"
  engine_version              = var.settings.engine_version
  instance_class              = var.settings.instance_class
  db_name                     = var.settings.db_name
  username                    = var.settings.username
  port                        = var.settings.port
  manage_master_user_password = true
  allocated_storage           = var.settings.allocated_storage_gib
  storage_type                = "gp3"
  storage_encrypted           = true
  db_subnet_group_name        = aws_db_subnet_group.this.name
  vpc_security_group_ids      = [var.security_group_id]
  publicly_accessible         = false
  multi_az                    = var.settings.multi_az
  backup_retention_period     = var.settings.backup_retention_days
  deletion_protection         = var.settings.deletion_protection
  skip_final_snapshot         = var.settings.skip_final_snapshot
  final_snapshot_identifier   = var.settings.skip_final_snapshot ? null : var.settings.final_snapshot_identifier
}
