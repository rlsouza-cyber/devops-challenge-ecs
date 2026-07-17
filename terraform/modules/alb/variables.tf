variable "app_name"           { type = string }
variable "environment"       { type = string }
variable "vpc_id"            { type = string }
variable "public_subnet_ids" { type = list(string) }
variable "internal"          { type = bool;   default = false }
variable "tags"              { type = map(string); default = {} }
