terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.70, < 7.0"
    }
  }

  # Estado remoto en S3 con bloqueo nativo (use_lockfile).
  # El bucket se pasa al ejecutar "terraform init" (ver README), así no queda fijo en el código.
  backend "s3" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Proyecto   = var.proyecto
      Gestionado = "terraform"
      Curso      = "Topicos-Especiales-1SF242"
    }
  }
}
