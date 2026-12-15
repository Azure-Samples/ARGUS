// Identity for the GitHub Actions release job. It can build images with
// ACR Tasks and update the two existing Container Apps, and nothing else.
// Deploy it separately with an account that can assign roles.
targetScope = 'resourceGroup'

@description('Name of the existing container registry that the apps pull from.')
param registryName string

@description('Name of the existing backend Container App.')
param backendAppName string

@description('Name of the existing frontend Container App.')
param frontendAppName string

@description('Exact OIDC subject of the GitHub release job. It depends on the repository\'s subject claim template, for example repo:OWNER/REPO:environment:production.')
param githubOidcSubject string

param identityName string = 'id-argus-github-release'
param location string = resourceGroup().location

var containerRegistryTasksContributor = 'fb382eab-e894-4461-af04-94435c366c3f'
var containerAppsContributor = '358470bc-b998-42bd-ab17-a7e34c199c0f'

resource registry 'Microsoft.ContainerRegistry/registries@2023-07-01' existing = {
  name: registryName
}

resource backendApp 'Microsoft.App/containerApps@2024-03-01' existing = {
  name: backendAppName
}

resource frontendApp 'Microsoft.App/containerApps@2024-03-01' existing = {
  name: frontendAppName
}

resource releaseIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: identityName
  location: location
  tags: {
    solution: 'ARGUS-1.0'
    purpose: 'github-release'
  }
}

resource githubCredential 'Microsoft.ManagedIdentity/userAssignedIdentities/federatedIdentityCredentials@2023-01-31' = {
  parent: releaseIdentity
  name: 'github-release'
  properties: {
    issuer: 'https://token.actions.githubusercontent.com'
    subject: githubOidcSubject
    audiences: [
      'api://AzureADTokenExchange'
    ]
  }
}

// In RBAC-only registry permissions mode (the mode infra/main.bicep creates),
// ACR quick builds push with the registry's own credentials, so the identity
// needs no data-plane push role.
resource registryTasksRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(registry.id, releaseIdentity.id, containerRegistryTasksContributor)
  scope: registry
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', containerRegistryTasksContributor)
    principalId: releaseIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource backendDeployRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(backendApp.id, releaseIdentity.id, containerAppsContributor)
  scope: backendApp
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', containerAppsContributor)
    principalId: releaseIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

resource frontendDeployRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(frontendApp.id, releaseIdentity.id, containerAppsContributor)
  scope: frontendApp
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', containerAppsContributor)
    principalId: releaseIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

output AZURE_CLIENT_ID string = releaseIdentity.properties.clientId
output AZURE_TENANT_ID string = releaseIdentity.properties.tenantId
output AZURE_SUBSCRIPTION_ID string = subscription().subscriptionId
