.PHONY: up load v2 down eks-init eks-deploy eks-destroy

up:          ## локальний кластер kind + деплой v1
	./scripts/local-up.sh
load:        ## навантаження для HPA
	./scripts/load.sh
v2:          ## rolling update на v2 моделі
	./scripts/rollout-v2.sh
down:        ## видалити локальний кластер
	./scripts/local-down.sh

eks-init:    ## VPC + EKS + ECR (платно!)
	terraform -chdir=terraform/eks init && terraform -chdir=terraform/eks apply
eks-deploy:  ## образ у ECR + деплой overlay eks
	./scripts/eks-deploy.sh
eks-destroy: ## прибрати все в AWS після заняття
	kubectl delete -k k8s/overlays/eks --ignore-not-found
	terraform -chdir=terraform/eks destroy
