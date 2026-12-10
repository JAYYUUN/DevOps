output "instance_ids" {
  value = { for name, instance in aws_instance.this : name => instance.id }
}
