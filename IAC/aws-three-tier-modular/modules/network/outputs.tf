output "vpc_id" {
  value = aws_vpc.this.id
}

output "subnet_ids" {
  description = "Subnet IDs indexed by tier, then by availability zone."
  value = {
    for tier in local.tiers : tier => {
      for az in keys(var.subnets) : az => aws_subnet.this["${tier}/${az}"].id
    }
  }
}
