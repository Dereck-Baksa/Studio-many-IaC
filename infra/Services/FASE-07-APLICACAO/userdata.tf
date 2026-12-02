locals {
  userdata_vars = {
    name_prefix                 = var.name_prefix
    leader_private_ip           = var.leader_private_ip
    swarm_token_port            = var.swarm_token_port
    backend_image               = var.backend_image
    front_image                 = var.front_image
    worker_image                = var.worker_image
    mysql_image                 = var.mysql_image
    rabbitmq_image              = var.rabbitmq_image
    waha_image                  = var.waha_image
    mysql_database              = var.mysql_database
    mysql_user                  = var.mysql_user
    mysql_root_password         = var.mysql_root_password
    mysql_password              = var.mysql_password
    rabbitmq_user               = var.rabbitmq_user
    rabbitmq_password           = var.rabbitmq_password
    jwt_secret                  = var.jwt_secret
    jwt_validity                = var.jwt_validity
    google_client_id            = var.google_client_id
    google_client_secret        = var.google_client_secret
    cors_placeholder            = var.cors_allowed_origins_placeholder
    email_provider              = var.email_provider
    email_from                  = var.email_from
    mail_host                   = var.mail_host
    mail_port                   = var.mail_port
    mail_username               = var.mail_username
    mail_password               = var.mail_password
    waha_session                = var.waha_session
    whatsapp_provider           = var.whatsapp_provider
    waha_api_key                = var.waha_api_key
  }
}
