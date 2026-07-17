variable "environment"          { type = string }
variable "aws_region"           { type = string }
variable "aws_account_id"       { type = string }
variable "oidc_provider_arn"    { type = string }
variable "gitlab_project_path"  { type = string }
variable "allowed_branch"       { type = string; default = "main" }
variable "ecr_repository_arns"  { type = list(string) }
variable "tf_state_bucket"      { type = string }
variable "tf_lock_table"        { type = string }
variable "tags"                 { type = map(string); default = {} }

output "gitlab_ci_role_arn"           { value = aws_iam_role.gitlab_ci.arn }
output "ecs_task_execution_role_arn"  { value = aws_iam_role.ecs_task_execution.arn }
