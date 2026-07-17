variable "aws_region"          { type = string; default = "us-east-1" }
variable "image_tag"           { type = string; description = "SHA do commit da imagem ECR" }
variable "gitlab_project_path" { type = string; description = "Ex: rlsouza-cyber/devops-challenge-ecs" }
variable "tf_state_bucket"     { type = string; description = "Nome do bucket S3 para o Terraform state" }
