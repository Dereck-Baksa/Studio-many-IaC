
provider "aws" {
  region = "us-east-1"
}

# Os recursos Lambda e EventBridge foram migrados para infra/cloudformation.yml.
# Aplique esta configuracao vazia uma vez para remover os recursos legados do state.
