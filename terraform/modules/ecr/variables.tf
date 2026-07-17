variable "repository_name" {
  type        = string
  description = "Nome do repositório ECR"
}

variable "tags" {
  type        = map(string)
  default     = {}
  description = "Tags aplicadas ao repositório"
}

output "repository_url" {
  value       = aws_ecr_repository.this.repository_url
  description = "URL completa do repositório ECR"
}

output "repository_arn" {
  value       = aws_ecr_repository.this.arn
}
