targetScope = 'resourceGroup'

@description('Environment name. Must match the GitHub Environment and the selected .bicepparam file.')
@allowed([
  'test'
  'prod'
])
param environment string = 'test'

@description('Project name used in every resource name.')
param projectName string = 'nbijcare'

@description('Azure region for all resources.')
param location string = 'centralindia'

@description('Location for the Static Web App. Use a region supported by Static Web Apps if centralindia is not available.')
param staticWebAppLocation string = location

@description('SQL server administrator login.')
param sqlAdminLogin string = 'nbijcareadmin'

@description('SQL server administrator password. Supplied at deployment time from a GitHub secret; never commit this value.')
@secure()
param sqlAdminPassword string

@description('Static Web Apps SKU name.')
param staticWebAppSkuName string = 'Free'

@description('Static Web Apps SKU tier.')
param staticWebAppSkuTier string = 'Free'

@description('App Service plan SKU name.')
param appServicePlanSkuName string = 'B1'

@description('App Service plan SKU tier.')
param appServicePlanSkuTier string = 'Basic'

@description('Azure SQL database SKU name.')
param sqlDbSkuName string = 'S0'

@description('Azure SQL database SKU tier.')
param sqlDbSkuTier string = 'Standard'

@description('Log Analytics workspace retention in days.')
param logRetentionInDays int = 30

@description('Application Insights retention in days.')
param appInsightsRetentionInDays int = 90

@description('Monthly budget amount in the billing currency.')
param monthlyBudgetAmount int = 1000

@description('Budget alert email address. The infrastructure workflow overrides this from the BUDGET_ALERT_EMAIL secret.')
param budgetAlertEmail string = 'budget-alerts@example.com'

@description('Optional storage account name. Leave empty to derive a deterministic name.')
param storageAccountName string = ''

@description('Azure Blob container used for patient documents.')
param storageContainerName string = 'patient-documents'

@description('Storage endpoint suffix, such as core.windows.net.')
param storageEndpointSuffix string = 'core.windows.net'

@description('First day of the current month used as the budget start date.')
param budgetStartDate string = format('{0}-{1}-01T00:00:00Z', utcNow('yyyy'), utcNow('MM'))

@description('Additional tags applied to every resource.')
param extraTags object = {}

@description('Key Vault public network access.')
@allowed([
  'Enabled'
  'Disabled'
])
param keyVaultPublicNetworkAccess string = 'Enabled'

@description('Key Vault default network action.')
@allowed([
  'Allow'
  'Deny'
])
param keyVaultDefaultAction string = 'Allow'

@description('Start IP address for the SQL firewall rule.')
param sqlFirewallStartIp string = '0.0.0.0'

@description('End IP address for the SQL firewall rule.')
param sqlFirewallEndIp string = '0.0.0.0'

var environmentLabel = environment
var tags = union({
  project: projectName
  environment: environmentLabel
  managedBy: 'bicep'
}, extraTags)

var logAnalyticsName = 'log-${projectName}-${environmentLabel}'
var appInsightsName = 'appi-${projectName}-${environmentLabel}'
var keyVaultName = 'kv-${projectName}-${environmentLabel}'
var sqlServerName = 'sql-${projectName}-${environmentLabel}-${location}'
var sqlDatabaseName = 'sqldb-${projectName}-${environmentLabel}'
var appServicePlanName = 'asp-${projectName}-api-${environmentLabel}'
var appServiceName = 'app-${projectName}-api-${environmentLabel}'
var staticWebAppName = 'swa-${projectName}-ui-${environmentLabel}'
var effectiveStorageAccountName = empty(storageAccountName) ? 'st${replace(projectName, '-', '')}${environmentLabel}' : storageAccountName

resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2022-10-01' = {
  name: logAnalyticsName
  location: location
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: logRetentionInDays
    features: {
      enableLogAccessUsingOnlyResourcePermissions: true
    }
  }
  tags: tags
}

resource appInsights 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  kind: 'workspace'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: logAnalytics.id
    RetentionInDays: appInsightsRetentionInDays
    DisableLocalAuth: true
  }
  tags: tags
}

resource keyVault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: keyVaultName
  location: location
  properties: {
    sku: {
      family: 'A'
      name: 'standard'
    }
    tenantId: tenant().tenantId
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: true
    publicNetworkAccess: keyVaultPublicNetworkAccess
    networkAcls: {
      defaultAction: keyVaultDefaultAction
      bypass: 'AzureServices'
    }
  }
  tags: tags
}

resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: effectiveStorageAccountName
  location: location
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    supportsHttpsTrafficOnly: true
  }
  tags: tags
}

resource storageBlobService 'Microsoft.Storage/storageAccounts/blobServices@2023-01-01' = {
  parent: storageAccount
  name: 'default'
}

resource storageContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-01-01' = {
  parent: storageBlobService
  name: storageContainerName
  properties: {
    publicAccess: 'None'
  }
}

var storageConnectionString = 'DefaultEndpointsProtocol=https;AccountName=${storageAccount.name};AccountKey=${storageAccount.listKeys().keys[0].value};EndpointSuffix=${storageEndpointSuffix}'

resource storageConnectionStringSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'storage-connection-string'
  properties: {
    value: storageConnectionString
  }
}

resource sqlServer 'Microsoft.Sql/servers@2022-05-01-preview' = {
  name: sqlServerName
  location: location
  properties: {
    administratorLogin: sqlAdminLogin
    administratorLoginPassword: sqlAdminPassword
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
    version: 'Current'
  }
  tags: tags
}

resource sqlFirewallAllowAzureServices 'Microsoft.Sql/servers/firewallRules@2022-05-01-preview' = {
  parent: sqlServer
  name: 'AllowAzureServices'
  properties: {
    startIpAddress: sqlFirewallStartIp
    endIpAddress: sqlFirewallEndIp
  }
}

resource sqlDatabase 'Microsoft.Sql/servers/databases@2022-05-01-preview' = {
  parent: sqlServer
  name: sqlDatabaseName
  location: location
  sku: {
    name: sqlDbSkuName
    tier: sqlDbSkuTier
  }
  properties: {
    zoneRedundant: false
  }
  tags: tags
}

var sqlConnectionString = 'Server=tcp:${sqlServer.properties.fullyQualifiedDomainName},1433;Database=${sqlDatabaseName};User ID=${sqlAdminLogin};Password=${sqlAdminPassword};Encrypt=True;TrustServerCertificate=False;Connection Timeout=30;'

resource sqlAdminPasswordSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'sql-admin-password'
  properties: {
    value: sqlAdminPassword
  }
}

resource sqlConnectionStringSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: keyVault
  name: 'sql-connection-string'
  properties: {
    value: sqlConnectionString
  }
}

resource appServicePlan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: appServicePlanName
  location: location
  kind: 'linux'
  sku: {
    name: appServicePlanSkuName
    tier: appServicePlanSkuTier
    capacity: 1
  }
  properties: {
    reserved: true
  }
  tags: tags
}

resource appService 'Microsoft.Web/sites@2023-12-01' = {
  name: appServiceName
  location: location
  kind: 'app,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: appServicePlan.id
    httpsOnly: true
    clientAffinityEnabled: false
    siteConfig: {
      linuxFxVersion: 'DOTNETCORE|10.0'
      alwaysOn: true
      minTlsVersion: '1.2'
      ftpsState: 'Disabled'
      http20Enabled: true
      appSettings: [
        {
          name: 'ASPNETCORE_ENVIRONMENT'
          value: environmentLabel == 'test' ? 'Testing' : 'Production'
        }
        {
          name: 'SQL_CONNECTION_STRING'
          value: '@Microsoft.KeyVault(SecretUri=${keyVault.properties.vaultUri}secrets/sql-connection-string/)'
        }
        {
          name: 'APPLICATIONINSIGHTS_CONNECTION_STRING'
          value: appInsights.properties.ConnectionString
        }
        {
          name: 'AzureBlobStorage__ConnectionString'
          value: '@Microsoft.KeyVault(SecretUri=${keyVault.properties.vaultUri}secrets/storage-connection-string/)'
        }
        {
          name: 'AZURE_BLOB_CONTAINER_NAME'
          value: storageContainerName
        }
      ]
    }
  }
  tags: tags
}

resource keyVaultSecretsUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: keyVault
  name: guid(keyVault.id, appService.id, 'KeyVaultSecretsUser')
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', '4633458b-17de-408a-b874-0445c86b69e6')
    principalId: appService.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource staticWebApp 'Microsoft.Web/staticSites@2023-12-01' = {
  name: staticWebAppName
  location: staticWebAppLocation
  sku: {
    name: staticWebAppSkuName
    tier: staticWebAppSkuTier
  }
  properties: {
    allowConfigFileUpdates: true
  }
  tags: tags
}

resource monthlyBudget 'Microsoft.Consumption/budgets@2026-06-01' = {
  name: 'budget-${projectName}-${environmentLabel}'
  properties: {
    amount: monthlyBudgetAmount
    category: 'Cost'
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: budgetStartDate
    }
    notifications: {
      Actual_50: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 50
        thresholdType: 'Actual'
        contactEmails: [ budgetAlertEmail ]
        contactGroups: []
        contactRoles: []
      }
      Actual_80: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 80
        thresholdType: 'Actual'
        contactEmails: [ budgetAlertEmail ]
        contactGroups: []
        contactRoles: []
      }
      Actual_100: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Actual'
        contactEmails: [ budgetAlertEmail ]
        contactGroups: []
        contactRoles: []
      }
      Forecast_100: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        thresholdType: 'Forecast'
        contactEmails: [ budgetAlertEmail ]
        contactGroups: []
        contactRoles: []
      }
    }
  }
}

output appServiceName string = appService.name
output appServiceDefaultHostName string = appService.properties.defaultHostName
output appServicePrincipalId string = appService.identity.principalId
output sqlServerName string = sqlServer.name
output sqlServerFqdn string = sqlServer.properties.fullyQualifiedDomainName
output sqlDatabaseName string = sqlDatabase.name
output keyVaultName string = keyVault.name
output keyVaultUri string = keyVault.properties.vaultUri
output staticWebAppName string = staticWebApp.name
output staticWebAppDefaultHostName string = staticWebApp.properties.defaultHostname
output logAnalyticsWorkspaceId string = logAnalytics.id
output appInsightsId string = appInsights.id
output storageAccountName string = storageAccount.name
output storageContainerName string = storageContainer.name
output budgetName string = monthlyBudget.name