# ---------------------------------------------------------------------------
# Configuracao geral (nao sensivel)
# ---------------------------------------------------------------------------

variable "region" {
  description = "Regiao AWS"
  type        = string
  default     = "us-east-1"
}

variable "name_prefix" {
  description = "Prefixo dos recursos (tags e stack)"
  type        = string
  default     = "dev-Essencia"
}

variable "instance_type" {
  description = "Tipo das 6 instancias EC2 do Swarm"
  type        = string
  default     = "t3.large"
}

variable "root_volume_gb" {
  description = "Tamanho do volume raiz (gp3) de cada instancia"
  type        = number
  default     = 30
}

variable "ami_ssm_parameter" {
  description = "Parametro SSM publico com o AMI Ubuntu 24.04"
  type        = string
  default     = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

variable "iam_instance_profile" {
  description = "Instance profile IAM existente (ex.: LabInstanceProfile do AWS Academy)"
  type        = string
  default     = "LabInstanceProfile"
}

variable "leader_private_ip" {
  description = "IP privado fixo do manager leader (precisa bater com o swarm advertise-addr)"
  type        = string
  default     = "10.0.1.10"
}

variable "vpc_cidr" {
  description = "CIDR da VPC"
  type        = string
  default     = "10.0.0.0/20"
}

variable "swarm_token_port" {
  description = "Porta do servidor HTTP temporario que distribui os tokens do Swarm"
  type        = number
  default     = 8081
}

# ---------------------------------------------------------------------------
# Imagens e aplicacao
# ---------------------------------------------------------------------------

variable "backend_image" {
  type    = string
  default = "billhebertpdc/studio-essencia-backend:latest"
}

variable "front_image" {
  type    = string
  default = "billhebertpdc/studio-essencia-front:latest"
}

variable "worker_image" {
  type    = string
  default = "billhebertpdc/studio-essencia-actions-service:latest"
}

variable "mysql_image" {
  type    = string
  default = "mysql:8.4"
}

variable "rabbitmq_image" {
  type    = string
  default = "rabbitmq:4-management"
}

variable "waha_image" {
  type    = string
  default = "devlikeapro/waha:latest"
}

# ---------------------------------------------------------------------------
# Configuracao de servico (nao sensivel)
# ---------------------------------------------------------------------------

variable "mysql_database" {
  type    = string
  default = "studioessencia"
}

variable "mysql_user" {
  type    = string
  default = "admin"
}

variable "rabbitmq_user" {
  type    = string
  default = "admin"
}

variable "jwt_validity" {
  type    = string
  default = "3600"
}

variable "google_client_id" {
  description = "Client ID publico do login Google"
  type        = string
}

variable "cors_allowed_origins_placeholder" {
  description = "Valor inicial de CORS_ALLOWEDORIGINS (o bootstrap substitui pelo IP publico)"
  type        = string
  default     = "http://localhost:5173"
}

variable "waha_session" {
  type    = string
  default = "default"
}

variable "email_provider" {
  type    = string
  default = "smtp"
}

variable "email_from" {
  type    = string
  default = ""
}

variable "mail_host" {
  type    = string
  default = "smtp.gmail.com"
}

variable "mail_port" {
  type    = string
  default = "587"
}

variable "mail_username" {
  type    = string
  default = ""
}

variable "whatsapp_provider" {
  type    = string
  default = "waha"
}

# ---------------------------------------------------------------------------
# Segredos — preencher em terraform.tfvars (nunca commitar)
# ---------------------------------------------------------------------------

variable "mysql_root_password" {
  description = "Senha root do MySQL"
  type        = string
  sensitive   = true
}

variable "mysql_password" {
  description = "Senha do usuario da aplicacao no MySQL"
  type        = string
  sensitive   = true
}

variable "rabbitmq_password" {
  description = "Senha do RabbitMQ"
  type        = string
  sensitive   = true
}

variable "jwt_secret" {
  description = "Segredo de assinatura do JWT"
  type        = string
  sensitive   = true
}

variable "google_client_secret" {
  description = "Client secret do login Google"
  type        = string
  sensitive   = true
}

variable "mail_password" {
  description = "Senha de app SMTP (ex.: Gmail app password)"
  type        = string
  sensitive   = true
}

variable "waha_api_key" {
  description = "API key usada pelo worker para falar com o WAHA"
  type        = string
  sensitive   = true
  default     = "admin"
}
