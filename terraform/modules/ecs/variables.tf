variable "app_name"                  { type = string }
variable "environment"              { type = string }
variable "aws_region"               { type = string }
variable "ecr_repository_url"       { type = string }
variable "image_tag"                { type = string }
variable "task_execution_role_arn"  { type = string }
variable "task_cpu"                 { type = number; default = 256 }   # 0.25 vCPU
variable "task_memory"              { type = number; default = 512 }   # 512 MB
variable "desired_count"            { type = number; default = 1 }
variable "vpc_id"                   { type = string }
variable "private_subnet_ids"       { type = list(string) }
variable "alb_security_group_id"    { type = string }
variable "target_group_arn"         { type = string }
variable "max_transaction_amount"   { type = string; default = "100000.00" }
variable "fraud_check_enabled"      { type = bool;   default = false }
variable "tags"                     { type = map(string); default = {} }

output "cluster_name"   { value = aws_ecs_cluster.this.name }
output "service_name"   { value = aws_ecs_service.app.name }
output "log_group_name" { value = aws_cloudwatch_log_group.app.name }
