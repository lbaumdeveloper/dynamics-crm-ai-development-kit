packer {
  required_plugins {
    hyperv = {
      source  = "github.com/hashicorp/hyperv"
      version = "~> 1.1"
    }
  }
}

variable "iso_url" {
  type        = string
  description = "Path or URL of the Windows 11 Enterprise ISO."
}

variable "iso_checksum" {
  type        = string
  description = "ISO checksum, e.g. sha256:<hash>."
}

variable "image_name" {
  type    = string
  default = "Windows 11 Enterprise"
}

variable "product_key" {
  type        = string
  description = "KMS client key (GVLK) or MAK for Windows 11 Enterprise."
}

variable "time_zone" {
  type    = string
  default = "W. Europe Standard Time"
}

variable "build_switch" {
  type        = string
  description = "Hyper-V switch used only during the build. Needs access to the npm mirror (and BUILD_PROXY_URL if set)."
}

variable "admin_user" {
  type    = string
  default = "vmadmin"
}

variable "admin_password" {
  type        = string
  sensitive   = true
  description = "Build-time admin password. Letters and digits only (it is embedded in XML). Rotated per VM by host/New-DevVm.ps1."
}

variable "dev_user" {
  type    = string
  default = "dev"
}

variable "gateway_url" {
  type = string
}

variable "proxy_url" {
  type        = string
  description = "Egress proxy as full URL, e.g. http://egress-proxy.corp.local:3128."
}

variable "no_proxy" {
  type        = string
  description = "Comma-separated hosts reached without the proxy, at least the CE dev org host."
}

variable "npm_registry" {
  type = string
}

variable "nuget_source" {
  type        = string
  description = "Internal NuGet v3 feed URL (index.json)."
}

variable "crm_dev_url" {
  type        = string
  description = "Dev org URL including the org name, e.g. https://crm-dev.corp.local/ContosoDev."
}

variable "crm_dev_api_version" {
  type    = string
  default = "v9.0"
}

variable "build_proxy_url" {
  type    = string
  default = ""
}

variable "claude_code_version" {
  type    = string
  default = "2.1.345"
}

variable "install_codex" {
  type    = bool
  default = false
}

variable "codex_version" {
  type    = string
  default = "0.177.4"
}

variable "typescript_version" {
  type    = string
  default = "5.9.3"
}

variable "eslint_version" {
  type    = string
  default = "10.17.0"
}

variable "output_directory" {
  type    = string
  default = "output"
}

locals {
  provision_env = [
    "DEV_USER=${var.dev_user}",
    "GATEWAY_URL=${var.gateway_url}",
    "PROXY_URL=${var.proxy_url}",
    "NO_PROXY_LIST=${var.no_proxy}",
    "NPM_REGISTRY=${var.npm_registry}",
    "NUGET_SOURCE=${var.nuget_source}",
    "CRM_DEV_URL=${var.crm_dev_url}",
    "CRM_DEV_API_VERSION=${var.crm_dev_api_version}",
    "BUILD_PROXY_URL=${var.build_proxy_url}",
    "CLAUDE_CODE_VERSION=${var.claude_code_version}",
    "INSTALL_CODEX=${var.install_codex}",
    "CODEX_VERSION=${var.codex_version}",
    "TYPESCRIPT_VERSION=${var.typescript_version}",
    "ESLINT_VERSION=${var.eslint_version}",
  ]
}

source "hyperv-iso" "devvm" {
  iso_url      = var.iso_url
  iso_checksum = var.iso_checksum

  generation            = 2
  enable_secure_boot    = true
  secure_boot_template  = "MicrosoftWindows"
  enable_tpm            = true
  cpus                  = 4
  memory                = 8192
  disk_size             = 130048
  enable_dynamic_memory = false
  switch_name           = var.build_switch
  guest_additions_mode  = "disable"

  http_directory = "${path.root}/../installers"

  cd_content = {
    "autounattend.xml" = templatefile("${path.root}/answer/autounattend.pkrtpl.xml", {
      image_name     = var.image_name
      product_key    = var.product_key
      time_zone      = var.time_zone
      admin_user     = var.admin_user
      admin_password = var.admin_password
    })
  }

  boot_wait    = "1s"
  boot_command = ["<spacebar><wait><spacebar><wait><spacebar>"]

  communicator   = "winrm"
  winrm_username = var.admin_user
  winrm_password = var.admin_password
  winrm_timeout  = "4h"

  shutdown_command = "C:\\Windows\\System32\\Sysprep\\sysprep.exe /generalize /oobe /shutdown /quiet /mode:vm /unattend:C:\\Windows\\System32\\Sysprep\\unattend.xml"
  shutdown_timeout = "1h"

  output_directory = var.output_directory
  vm_name          = "devvm-golden"
}

build {
  sources = ["source.hyperv-iso.devvm"]

  provisioner "powershell" {
    inline = ["New-Item -ItemType Directory -Force -Path C:\\Build | Out-Null"]
  }

  provisioner "file" {
    sources = [
      "${path.root}/../provision",
      "${path.root}/../config",
      "${path.root}/../vm",
      "${path.root}/../build/installers.json",
      "${path.root}/../build/installers.lock.json",
      "${path.root}/../../crm-kit",
      "${path.root}/../../crm-dev-mcp",
    ]
    destination = "C:\\Build\\"
  }

  provisioner "powershell" {
    environment_vars = concat(local.provision_env, ["INSTALLER_BASE_URL=http://${build.PackerHTTPAddr}"])
    scripts = [
      "${path.root}/../provision/05-fetch-installers.ps1",
      "${path.root}/../provision/00-base.ps1",
      "${path.root}/../provision/10-git.ps1",
      "${path.root}/../provision/20-buildtools.ps1",
    ]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  provisioner "powershell" {
    environment_vars = local.provision_env
    scripts = [
      "${path.root}/../provision/30-node.ps1",
      "${path.root}/../provision/40-crm-tools.ps1",
      "${path.root}/../provision/50-agents.ps1",
      "${path.root}/../provision/60-crm-kit.ps1",
      "${path.root}/../provision/70-policy.ps1",
    ]
  }

  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  provisioner "powershell" {
    inline = ["& C:\\Tools\\vm\\Test-DevImage.ps1"]
  }

  provisioner "powershell" {
    scripts = ["${path.root}/../provision/90-finalize.ps1"]
  }
}
