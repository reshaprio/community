# Install reShapr on minikube

Development installation of the reShapr control plane and proxy, based on the [reShapr Helm charts](https://github.com/reshaprio/reshapr-helm-charts). The demo credentials below are for a local lab only. For a production setup, follow [Deploy reShapr on Kubernetes for Production](https://reshapr.io/docs/how-to-guides/deploy-kubernetes-production).

Tested with Helm charts 0.0.18 and reShapr 1.3.0. Replace `192.168.49.2` with the output of `minikube ip`.

## 1. Prerequisites

Control plane and proxy need ingresses, so the addon needs to be enabled.

```bash
minikube addons enable ingress
```

Ingresses are created with a Certificate. You can install CertManager and an issuer `cluster-cert-issuer` that is later referenced by the `helm install` commands:

```bash
# Install cert-manager
helm install cert-manager oci://quay.io/jetstack/charts/cert-manager \
  --version v1.20.4 \
  --namespace cert-manager \
  --create-namespace \
  --set crds.enabled=true

# Create a self-signed cluster issuer named 'cluster-cert-issuer' 
kubectl apply -f- <<EOF
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: cluster-cert-issuer
  namespace: cert-manager
spec:
  selfSigned: {}
EOF
```

## 2. Control plane (with embedded PostgreSQL)

```bash
kubectl create namespace reshapr-system

# Install with Helm
helm install reshapr-control-plane oci://quay.io/reshapr/reshapr-helm-charts/reshapr-control-plane --version 0.0.18 \
  --namespace reshapr-system \
  --set postgresql.enabled=true \
  --set postgresql.auth.password=admin \
  --set apiKey.value=dev-api-key-change-me-in-production \
  --set encryptionKey.activeKeyId=v1 \
  --set encryptionKey.keys.v1.value=ZGV2LWVuY3J5cHRpb24ta2V5LWNoYW5nZS1tZS0zMmI= \
  --set admin.nameValue=admin \
  --set admin.passwordValue=password \
  --set admin.emailValue=reshapr@example.com \
  --set admin.defaultGatewayTokensValue=my-super-secret-token-xyz \
  --set ingress.enabled=true \
  --set "ingress.ctrl.host=reshapr.$(minikube ip).nip.io" \
  --set reshapr-web-ui.enabled=true \
  --set "reshapr-web-ui.publicUrl=https://reshapr-ui.$(minikube ip).nip.io" \
  --set reshapr-web-ui.ingress.enabled=true \
  --set "reshapr-web-ui.ingress.annotations.cert-manager\.io/cluster-issuer=cluster-cert-issuer" \
  --set "reshapr-web-ui.ingress.hosts[0].host=reshapr-ui.$(minikube ip).nip.io" \
  --set "reshapr-web-ui.ingress.tls[0].hosts[0]=reshapr-ui.$(minikube ip).nip.io" \
  --set "reshapr-web-ui.ingress.tls[0].secretName=reshapr-web-ui-tls"

kubectl get pods -n reshapr-system
```

## 3. Proxy

The proxy gets its own Ingress here, needed for pattern 2. Pattern 3 removes it (see `03-gateway-only-exposure/reshapr-proxy-upgrade.sh`).

```bash
kubectl create namespace reshapr-proxies

# Install with Helm
helm install reshapr-proxy oci://quay.io/reshapr/reshapr-helm-charts/reshapr-proxy --version 0.0.18 \
  --namespace reshapr-proxies \
  --set gateway.idPrefix=acme \
  --set gateway.labels='env=dev;team=reshapr' \
  --set "gateway.fqdns=mcp.$(minikube ip).nip.io" \
  --set ingress.enabled=true \
  --set "ingress.hosts[0].host=mcp.$(minikube ip).nip.io" \
  --set gateway.controlPlane.host=reshapr-control-plane-ctrl.reshapr-system \
  --set gateway.controlPlane.port=5555 \
  --set gateway.controlPlane.token=reshapr-my-super-secret-token-xyz

kubectl get pods -n reshapr-proxies
kubectl get svc reshapr-proxy -n reshapr-proxies     # port 7777, used by agentgateway
```

## 4. CLI login and first service

```bash
reshapr login --server https://reshapr.192.168.49.2.nip.io -u admin -p password -k
reshapr gateway-group list
reshapr import -u https://raw.githubusercontent.com/open-meteo/open-meteo/refs/heads/main/openapi/forecast.yml --backendEndpoint https://api.open-meteo.com
reshapr expo list        # note the Exposition path
```