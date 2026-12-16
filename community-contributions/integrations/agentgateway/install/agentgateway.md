# Install agentgateway on minikube

Commands used for this integration, based on the [agentgateway Helm installation guide](https://agentgateway.dev/docs/kubernetes/latest/documentation/install/helm/) and [Gateway setup](https://agentgateway.dev/docs/kubernetes/latest/documentation/setup/gateway/). Tested with agentgateway v1.8.1 and Gateway API 1.7.0.


## 1. Gateway API CRDs

```bash
# Install Kube GatewayAPI
export GWAPI_VERSION=1.7.0
kubectl apply --server-side --force-conflicts -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v$GWAPI_VERSION/standard-install.yaml
```

## 2. agentgateway CRDs and control plane

```bash
# Install AgentGateway CRDs
helm upgrade -i agentgateway-crds oci://cr.agentgateway.dev/charts/agentgateway-crds \
--create-namespace --namespace agentgateway-system \
--version v1.8.1

# Install AgentGateway control plane
helm upgrade -i agentgateway oci://cr.agentgateway.dev/charts/agentgateway \
  --namespace agentgateway-system \
  --version v1.8.1 \
  --set controller.image.pullPolicy=Always \
  --wait

# Check result
kubectl get pods -n agentgateway-system
```

## 3. The Gateway
Create a Gateway proxy from `agentgateway` gateway class:

```bash
# Create the proxy
kubectl apply -f- <<EOF
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata:
  name: agentgateway-proxy
  namespace: agentgateway-system
spec:
  gatewayClassName: agentgateway
  listeners:
  - protocol: HTTP
    port: 80
    name: http
    allowedRoutes:
      namespaces:
        from: All


# Verify it's working
kubectl get gateway agentgateway-proxy -n agentgateway-system
kubectl get deployment agentgateway-proxy -n agentgateway-system
```

## 4. Reach it on http://localhost:8080

Keep this running in a dedicated terminal:

```bash
kubectl port-forward deployment/agentgateway-proxy -n agentgateway-system 8080:80
```

## 5. Namespace for routes and backends

```bash
kubectl create namespace agentgateway-dev
```

## (Optional) 6. Access read-only UI on http://localhost:15000

```bash
kubectl port-forward deployment/agentgateway-proxy -n agentgateway-system 15000 
```