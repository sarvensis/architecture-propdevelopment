#!/bin/bash
set -e
mkdir -p certs
cd certs

API_SERVER=$(yq '.clusters[0].cluster.server' ~/.orbstack/k8s/config.yml)
CA_CERT=ca.crt

# Вытаскиваем CA из kubeconfig (base64 decode)
yq -r '.clusters[0].cluster."certificate-authority-data"' ~/.orbstack/k8s/config.yml | base64 -d > $CA_CERT

create_user() {
    local username=$1
    local group=$2

    echo "Создание пользователя: $username в группе: $group"

    # Приватный ключ
    openssl genrsa -out "${username}.key" 2048

    # CSR
    openssl req -new -key "${username}.key" -out "${username}.csr" -subj "/CN=${username}/O=${group}"

    # Создаём Kubernetes CSR-объект
    cat <<EOF | kubectl apply -f -
apiVersion: certificates.k8s.io/v1
kind: CertificateSigningRequest
metadata:
  name: ${username}
spec:
  request: $(base64 < "${username}.csr" | tr -d '\n')
  signerName: kubernetes.io/kube-apiserver-client
  usages:
  - client auth
EOF

    # Одобряем CSR
    kubectl certificate approve ${username}

    # Забираем подписанный сертификат
    kubectl get csr ${username} -o jsonpath='{.status.certificate}' | base64 -d > "${username}.crt"

    # kubeconfig для пользователя
    kubectl config set-cluster orbstack \
        --server=$API_SERVER \
        --certificate-authority=$CA_CERT \
        --kubeconfig="${username}-kubeconfig"

    kubectl config set-credentials "${username}" \
        --client-certificate="${username}.crt" \
        --client-key="${username}.key" \
        --kubeconfig="${username}-kubeconfig"

    # kubectl config set-context "${username}-context" \
    #     --cluster=orbstack \
    #     --user="${username}" \
    #     --kubeconfig="${username}-kubeconfig"

    # kubectl config use-context "${username}-context" --kubeconfig="${username}-kubeconfig"

    echo "Пользователь $username создан"
    echo "  kubeconfig: ${username}-kubeconfig"
    echo ""
}


# create_user "ivan-devops" "system:masters"
create_user "andrey-developer" "developers"
create_user "ivan-analitic" "viewers"

cd ..
