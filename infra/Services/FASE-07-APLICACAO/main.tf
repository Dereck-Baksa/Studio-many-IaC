data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

data "aws_ssm_parameter" "ubuntu_ami" {
  name = var.ami_ssm_parameter
}

# ---------------------------------------------------------------------------
# Rede
# ---------------------------------------------------------------------------

resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = { Name = "${var.name_prefix}-vpc" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = { Name = "${var.name_prefix}-igw" }
}

resource "aws_subnet" "az1" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = "${data.aws_region.current.name}a"
  map_public_ip_on_launch = true

  tags = { Name = "${var.name_prefix}-subnet-AZ1" }
}

resource "aws_subnet" "az2" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = "${data.aws_region.current.name}b"
  map_public_ip_on_launch = true

  tags = { Name = "${var.name_prefix}-subnet-AZ2" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = { Name = "${var.name_prefix}-rt-public" }
}

resource "aws_route_table_association" "az1" {
  subnet_id      = aws_subnet.az1.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "az2" {
  subnet_id      = aws_subnet.az2.id
  route_table_id = aws_route_table.public.id
}

# ---------------------------------------------------------------------------
# Security Groups
# ---------------------------------------------------------------------------

locals {
  public_tcp_ports = [22, 80, 443, 3000, 8080, 3306, 5672, 15672]
  swarm_tcp_ports  = [2377, 7946]
  swarm_udp_ports  = [7946, 4789]
  token_http_ports = [8081]
  vpc_cidr         = var.vpc_cidr
}

resource "aws_security_group" "front" {
  name        = "${var.name_prefix}-FrontSG"
  description = "Security Group para Camada de Front-end e Docker Swarm"
  vpc_id      = aws_vpc.main.id

  dynamic "ingress" {
    for_each = toset(local.public_tcp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  dynamic "ingress" {
    for_each = toset(concat(local.swarm_tcp_ports, local.token_http_ports))
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = [local.vpc_cidr]
    }
  }

  dynamic "ingress" {
    for_each = toset(local.swarm_udp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "udp"
      cidr_blocks = [local.vpc_cidr]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.name_prefix}-FrontSG" }
}

resource "aws_security_group" "back" {
  name        = "${var.name_prefix}-BackSG"
  description = "Security Group para Camada de Back-end e Docker Swarm"
  vpc_id      = aws_vpc.main.id

  dynamic "ingress" {
    for_each = toset(local.public_tcp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  dynamic "ingress" {
    for_each = toset(local.swarm_tcp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = [local.vpc_cidr]
    }
  }

  dynamic "ingress" {
    for_each = toset(local.swarm_udp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "udp"
      cidr_blocks = [local.vpc_cidr]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.name_prefix}-BackSG" }
}

resource "aws_security_group" "rabbitmq" {
  name        = "${var.name_prefix}-RabbitMQSG"
  description = "Security Group para Camada RabbitMQ e Docker Swarm"
  vpc_id      = aws_vpc.main.id

  dynamic "ingress" {
    for_each = toset(local.public_tcp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }

  dynamic "ingress" {
    for_each = toset(local.swarm_tcp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = [local.vpc_cidr]
    }
  }

  dynamic "ingress" {
    for_each = toset(local.swarm_udp_ports)
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "udp"
      cidr_blocks = [local.vpc_cidr]
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.name_prefix}-RabbitMQSG" }
}

# ---------------------------------------------------------------------------
# Instancias EC2
# ---------------------------------------------------------------------------

locals {
  common_tags = {
    Project     = "Essencia"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

resource "aws_instance" "front_az1" {
  ami                    = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.az1.id
  private_ip             = var.leader_private_ip
  vpc_security_group_ids = [aws_security_group.front.id]
  iam_instance_profile   = var.iam_instance_profile
  user_data              = templatefile("${path.module}/templates/leader-userdata.sh.tftpl", local.userdata_vars)

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = merge(local.common_tags, { Name = "FrontEC2AZ1" })
}

resource "aws_instance" "front_az2" {
  ami                    = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.az2.id
  vpc_security_group_ids = [aws_security_group.front.id]
  iam_instance_profile   = var.iam_instance_profile
  user_data              = templatefile("${path.module}/templates/joiner-userdata.sh.tftpl", merge(local.userdata_vars, { token_env = "$MANAGER_TOKEN" }))

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = merge(local.common_tags, { Name = "FrontEC2AZ2" })

  depends_on = [aws_instance.front_az1]
}

resource "aws_instance" "back_az1" {
  ami                    = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.az1.id
  vpc_security_group_ids = [aws_security_group.back.id]
  iam_instance_profile   = var.iam_instance_profile
  user_data              = templatefile("${path.module}/templates/joiner-userdata.sh.tftpl", merge(local.userdata_vars, { token_env = "$WORKER_TOKEN" }))

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = merge(local.common_tags, { Name = "BackEC2AZ1" })

  depends_on = [aws_instance.front_az1]
}

resource "aws_instance" "back_az2" {
  ami                    = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.az2.id
  vpc_security_group_ids = [aws_security_group.back.id]
  iam_instance_profile   = var.iam_instance_profile
  user_data              = templatefile("${path.module}/templates/joiner-userdata.sh.tftpl", merge(local.userdata_vars, { token_env = "$WORKER_TOKEN" }))

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = merge(local.common_tags, { Name = "BackEC2AZ2" })

  depends_on = [aws_instance.front_az1]
}

resource "aws_instance" "rabbitmq_az1" {
  ami                    = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.az1.id
  vpc_security_group_ids = [aws_security_group.rabbitmq.id]
  iam_instance_profile   = var.iam_instance_profile
  user_data              = templatefile("${path.module}/templates/joiner-userdata.sh.tftpl", merge(local.userdata_vars, { token_env = "$WORKER_TOKEN" }))

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = merge(local.common_tags, { Name = "RabbitMQEC2AZ1" })

  depends_on = [aws_instance.front_az1]
}

resource "aws_instance" "rabbitmq_az2" {
  ami                    = data.aws_ssm_parameter.ubuntu_ami.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.az2.id
  vpc_security_group_ids = [aws_security_group.rabbitmq.id]
  iam_instance_profile   = var.iam_instance_profile
  user_data              = templatefile("${path.module}/templates/joiner-userdata.sh.tftpl", merge(local.userdata_vars, { token_env = "$WORKER_TOKEN" }))

  root_block_device {
    volume_size = var.root_volume_gb
    volume_type = "gp3"
  }

  tags = merge(local.common_tags, { Name = "RabbitMQEC2AZ2" })

  depends_on = [aws_instance.front_az1]
}

# ---------------------------------------------------------------------------
# Elastic IPs (frente)
# ---------------------------------------------------------------------------

resource "aws_eip" "front_az1" {
  instance = aws_instance.front_az1.id
  domain   = "vpc"

  tags = { Name = "${var.name_prefix}-FrontEIP-AZ1" }
}

resource "aws_eip" "front_az2" {
  instance = aws_instance.front_az2.id
  domain   = "vpc"

  tags = { Name = "${var.name_prefix}-FrontEIP-AZ2" }
}

# ---------------------------------------------------------------------------
# Outputs
# ---------------------------------------------------------------------------

output "vpc_id" {
  value = aws_vpc.main.id
}

output "front_eip_az1" {
  description = "EIP publico da instancia FrontAZ1"
  value       = aws_eip.front_az1.public_ip
}

output "front_eip_az2" {
  description = "EIP publico da instancia FrontAZ2"
  value       = aws_eip.front_az2.public_ip
}

output "leader_public_ip" {
  description = "IP publico da instancia leader (FrontEC2AZ1)"
  value       = aws_instance.front_az1.public_ip
}

output "instance_ids" {
  value = {
    front_az1    = aws_instance.front_az1.id
    front_az2    = aws_instance.front_az2.id
    back_az1     = aws_instance.back_az1.id
    back_az2     = aws_instance.back_az2.id
    rabbitmq_az1 = aws_instance.rabbitmq_az1.id
    rabbitmq_az2 = aws_instance.rabbitmq_az2.id
  }
}
