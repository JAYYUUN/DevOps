locals {
  tiers = ["public", "web", "was", "db"]
  subnet_specs = merge([
    for az, cidrs in var.subnets : {
      for tier in local.tiers : "${tier}/${az}" => {
        tier = tier
        az   = az
        cidr = cidrs[tier]
      }
    }
  ]...)
  single_nat_az = var.nat_primary_az == null ? sort(keys(var.subnets))[0] : var.nat_primary_az
  nat_azs       = var.nat_mode == "per_az" ? toset(keys(var.subnets)) : toset([local.single_nat_az])
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = var.name }
}

resource "aws_subnet" "this" {
  for_each          = local.subnet_specs
  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  tags              = { Name = "${var.name}-${each.value.tier}-${each.value.az}" }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = var.name }
}

resource "aws_eip" "nat" {
  for_each = local.nat_azs
  domain   = "vpc"
  tags     = { Name = "${var.name}-nat-${each.key}" }
}

resource "aws_nat_gateway" "this" {
  for_each      = local.nat_azs
  allocation_id = aws_eip.nat[each.key].id
  subnet_id     = aws_subnet.this["public/${each.key}"].id
  tags          = { Name = "${var.name}-${each.key}" }

  depends_on = [aws_internet_gateway.this, aws_route_table_association.public]
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table" "compute" {
  for_each = local.nat_azs
  vpc_id   = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this[each.key].id
  }
}

resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
}

resource "aws_route_table_association" "public" {
  for_each       = var.subnets
  subnet_id      = aws_subnet.this["public/${each.key}"].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "compute" {
  for_each = {
    for key, subnet in local.subnet_specs : key => subnet if contains(["web", "was"], subnet.tier)
  }
  subnet_id      = aws_subnet.this[each.key].id
  route_table_id = aws_route_table.compute[var.nat_mode == "per_az" ? each.value.az : local.single_nat_az].id
}

resource "aws_route_table_association" "db" {
  for_each       = var.subnets
  subnet_id      = aws_subnet.this["db/${each.key}"].id
  route_table_id = aws_route_table.db.id
}
