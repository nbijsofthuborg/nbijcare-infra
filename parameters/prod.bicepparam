using '../main.bicep'

param environment = 'prod'
param projectName = 'nbijcare'
param location = 'centralindia'

param sqlAdminLogin = 'nbijcareadmin'

param staticWebAppSkuName = 'Free'
param staticWebAppSkuTier = 'Free'

param staticWebAppLocation = 'centralus'

param appServicePlanSkuName = 'B1'
param appServicePlanSkuTier = 'Basic'

param sqlDbSkuName = 'S0'
param sqlDbSkuTier = 'Standard'

param logRetentionInDays = 90
param appInsightsRetentionInDays = 365

param monthlyBudgetAmount = 3000
param budgetAlertEmail = 'budget-alerts@example.com'

// Overridden at deploy time by the GitHub environment secret SQL_ADMIN_PASSWORD.
param sqlAdminPassword = ''