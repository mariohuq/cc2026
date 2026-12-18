variable "app_cred_id" {
  type = string
}

variable "app_cred_secret" {
  type      = string
  sensitive = true
}

variable "image_name" {
  type    = string
  default = "ubuntu-26.04"
}

variable "server_flavor" {
  type    = string
  default = "m1.small"
}

variable "key_pair" {
  type    = string
  default = "jenkins-mhq"
}

variable "network_name" {
  type    = string
  default = "students-net"
}