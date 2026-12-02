    terraform {
      required_version = ">= 1.0"
      required_providers {
        azurerm = {
          source  = "hashicorp/azurerm"
          version = "~> 4.0"
        }
      }
    }
    
    # No subscription_id: read from ARM_SUBSCRIPTION_ID.
    provider "azurerm" {
      features {}
    }
    
    resource "azurerm_resource_group" "aks" {
      name     = "rg-cloud-course-aks"
      location = "centralus"
    }
    
    resource "azurerm_kubernetes_cluster" "main" {
      name                = "mercury-cluster"
      location            = azurerm_resource_group.aks.location
      resource_group_name = azurerm_resource_group.aks.name
      dns_prefix          = "mercury"
      kubernetes_version  = "1.35"
    
      default_node_pool {
        name       = "default"
        node_count = 1
        vm_size    = "Standard_D2as_v7"
      }
    
      identity {
        type = "SystemAssigned"
      }
    
      network_profile {
        network_plugin     = "azure"
        network_policy     = "cilium"
        network_data_plane = "cilium"
      }
    
      # NEW: the portal's "Enable secrets store CSI driver" checkbox
      key_vault_secrets_provider {
        secret_rotation_enabled = false
      }
    }
    
    ## DB (same as phase 3)
    
    resource "azurerm_postgresql_flexible_server" "n8n_db" {
      name                = "psql-n8n-mercury-har"
      resource_group_name = azurerm_resource_group.aks.name
      location            = azurerm_resource_group.aks.location
      zone                = "2" # same as phase 3 (delete if your region had no zones)
    
      administrator_login    = "n8nadmin"
      administrator_password = "n8n-password-123"
    
      sku_name   = "B_Standard_B1ms"
      storage_mb = 32768
      version    = "16"
    
      backup_retention_days = 7
    
      public_network_access_enabled = true
    }
    
    resource "azurerm_postgresql_flexible_server_configuration" "disable_ssl" {
      name      = "require_secure_transport"
      server_id = azurerm_postgresql_flexible_server.n8n_db.id
      value     = "OFF"
    }
    
    resource "azurerm_postgresql_flexible_server_database" "n8n" {
      name      = "n8n"
      server_id = azurerm_postgresql_flexible_server.n8n_db.id
    }
    
    resource "azurerm_postgresql_flexible_server_firewall_rule" "allow_azure_services" {
      name             = "AllowAzureServices"
      server_id        = azurerm_postgresql_flexible_server.n8n_db.id
      start_ip_address = "0.0.0.0"
      end_ip_address   = "0.0.0.0"
    }
    
    output "db_host" {
      value = azurerm_postgresql_flexible_server.n8n_db.fqdn
    }
    
    output "db_name" {
      value = azurerm_postgresql_flexible_server_database.n8n.name
    }
    
    output "db_user" {
      value = azurerm_postgresql_flexible_server.n8n_db.administrator_login
    }
    
    ## Key vault (NEW)
    
    data "azurerm_client_config" "current" {}
    
    resource "azurerm_key_vault" "mercury_vault" {
      name                = "kv-n8n-mercury-har" # he used "kv-n8n-mercury"; names are global
      location            = azurerm_resource_group.aks.location
      resource_group_name = azurerm_resource_group.aks.name
      tenant_id           = data.azurerm_client_config.current.tenant_id
      sku_name            = "standard"
    
      # Make it easy to destroy and recreate
      soft_delete_retention_days = 7
      purge_protection_enabled   = false
    
      # Access through Azure roles instead of access policies
      rbac_authorization_enabled = true
      depends_on                 = [azurerm_kubernetes_cluster.main]
    }
    
    # Give yourself permission to manage secrets
    resource "azurerm_role_assignment" "kv_admin" {
      scope                = azurerm_key_vault.mercury_vault.id
      role_definition_name = "Key Vault Administrator"
      principal_id         = data.azurerm_client_config.current.object_id
    }
    
    # Let the cluster's secrets provider read secrets
    resource "azurerm_role_assignment" "aks_keyvault_secrets_provider" {
      scope                = azurerm_key_vault.mercury_vault.id
      role_definition_name = "Key Vault Secrets User"
      principal_id         = azurerm_kubernetes_cluster.main.key_vault_secrets_provider[0].secret_identity[0].object_id
    }
    
    # Create the secrets
    resource "azurerm_key_vault_secret" "db_host" {
      name         = "db-host"
      value        = azurerm_postgresql_flexible_server.n8n_db.fqdn
      key_vault_id = azurerm_key_vault.mercury_vault.id
      depends_on   = [azurerm_role_assignment.kv_admin]
    }
    
    resource "azurerm_key_vault_secret" "db_name" {
      name         = "db-name"
      value        = azurerm_postgresql_flexible_server_database.n8n.name
      key_vault_id = azurerm_key_vault.mercury_vault.id
      depends_on   = [azurerm_role_assignment.kv_admin]
    }
    
    resource "azurerm_key_vault_secret" "db_user" {
      name         = "db-user"
      value        = azurerm_postgresql_flexible_server.n8n_db.administrator_login
      key_vault_id = azurerm_key_vault.mercury_vault.id
      depends_on   = [azurerm_role_assignment.kv_admin]
    }
    
    resource "azurerm_key_vault_secret" "db_password" {
      name         = "db-password"
      value        = "n8n-password-123"
      key_vault_id = azurerm_key_vault.mercury_vault.id
      depends_on   = [azurerm_role_assignment.kv_admin]
    }
    
    output "key_vault_name" {
      value = azurerm_key_vault.mercury_vault.name
    }
    
    output "key_vault_uri" {
      value = azurerm_key_vault.mercury_vault.vault_uri
    }
    
    output "aks_keyvault_secrets_provider_client_id" {
      value       = azurerm_kubernetes_cluster.main.key_vault_secrets_provider[0].secret_identity[0].client_id
      description = "AKS Key Vault Secrets Provider Client ID for use in SecretProviderClass"
    }