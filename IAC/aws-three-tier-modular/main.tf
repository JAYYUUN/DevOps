locals {
  listener_and_service_ports = {
    public_alb   = var.public_alb.listener_port
    web          = var.web.service_port
    internal_alb = var.internal_alb.listener_port
    was          = var.was.service_port
    db           = var.rds.port
  }
}

module "network" {
  source = "./modules/network"

  name           = var.project_name
  vpc_cidr       = var.network.vpc_cidr
  subnets        = var.network.subnets
  nat_mode       = var.network.nat_mode
  nat_primary_az = var.network.nat_primary_az
}

module "security" {
  source = "./modules/security"

  name                    = var.project_name
  vpc_id                  = module.network.vpc_id
  public_alb_client_cidrs = var.security.public_alb_ingress_cidrs
  ports                   = local.listener_and_service_ports
}

module "rds" {
  source = "./modules/rds"

  name              = var.project_name
  subnet_ids        = values(module.network.subnet_ids.db)
  security_group_id = module.security.security_group_ids.db
  settings          = var.rds
}

module "was" {
  source = "./modules/compute"

  name                 = "${var.project_name}-was"
  subnets_by_az        = module.network.subnet_ids.was
  security_group_id    = module.security.security_group_ids.was
  ami_id               = var.was.ami_id == null ? data.aws_ssm_parameter.al2023[0].value : var.was.ami_id
  instance_type        = var.was.instance_type
  instances_per_az     = var.was.instances_per_az
  root_volume_size_gib = var.was.root_volume_size_gib
  iam_instance_profile = aws_iam_instance_profile.was.name
  user_data = templatefile("${path.module}/templates/was.sh.tftpl", {
    region           = var.aws_region
    listen_port      = var.was.service_port
    health_path      = var.internal_alb.health_check_path
    db_host          = module.rds.host
    db_port          = var.rds.port
    db_name          = var.rds.db_name
    secret_arn       = module.rds.secret_arn
    app              = file("${path.module}/templates/app.py")
    cloudwatch_setup = local.cloudwatch_setup.was
  })

  depends_on = [module.network, module.security, aws_iam_role_policy.was_secret, aws_iam_role_policy_attachment.cloudwatch["was"]]
}

module "internal_alb" {
  source = "./modules/alb"

  name              = "${var.project_name}-int"
  internal          = true
  vpc_id            = module.network.vpc_id
  subnet_ids        = values(module.network.subnet_ids.was)
  security_group_id = module.security.security_group_ids.internal_alb
  listener_port     = var.internal_alb.listener_port
  target_port       = var.was.service_port
  health_check_path = var.internal_alb.health_check_path
  target_ids        = module.was.instance_ids
}

module "web" {
  source = "./modules/compute"

  name                 = "${var.project_name}-web"
  subnets_by_az        = module.network.subnet_ids.web
  security_group_id    = module.security.security_group_ids.web
  ami_id               = var.web.ami_id == null ? data.aws_ssm_parameter.al2023[0].value : var.web.ami_id
  instance_type        = var.web.instance_type
  instances_per_az     = var.web.instances_per_az
  root_volume_size_gib = var.web.root_volume_size_gib
  iam_instance_profile = aws_iam_instance_profile.web.name
  user_data = templatefile("${path.module}/templates/web.sh.tftpl", {
    listen_port      = var.web.service_port
    health_path      = var.public_alb.health_check_path
    upstream_host    = module.internal_alb.dns_name
    upstream_port    = var.internal_alb.listener_port
    cloudwatch_setup = local.cloudwatch_setup.web
  })

  depends_on = [module.network, module.security, aws_iam_role_policy_attachment.cloudwatch["web"]]
}

module "public_alb" {
  source = "./modules/alb"

  name              = "${var.project_name}-pub"
  internal          = false
  vpc_id            = module.network.vpc_id
  subnet_ids        = values(module.network.subnet_ids.public)
  security_group_id = module.security.security_group_ids.public_alb
  listener_port     = var.public_alb.listener_port
  listener_protocol = var.public_alb.listener_protocol
  certificate_arn   = var.public_alb.certificate_arn
  target_port       = var.web.service_port
  health_check_path = var.public_alb.health_check_path
  target_ids        = module.web.instance_ids

  depends_on = [module.network]
}

module "waf" {
  source = "./modules/waf"

  count = var.waf.enabled ? 1 : 0

  name         = "${var.project_name}-waf"
  resource_arn = module.public_alb.arn
}
