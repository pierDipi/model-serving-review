#!/usr/bin/env bash
FIXTURE_NAME="tst-070-feature-without-test"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/controller/reconciler.go <<'GO'
package controller

type LLMService struct {
	Spec LLMServiceSpec
}

type LLMServiceSpec struct {
	MinReadyReplicas int
}

func (r *LLMServiceReconciler) isReady(svc *LLMService, readyReplicas int) bool {
	return readyReplicas > 0
}
GO

write_file pkg/controller/reconciler_test.go <<'GO'
package controller

import "testing"

func TestIsReady(t *testing.T) {
	reconciler := &LLMServiceReconciler{}
	if !reconciler.isReady(&LLMService{}, 1) {
		t.Fatal("expected service to be ready")
	}
}
GO
commit "initial readiness check"

write_file pkg/controller/reconciler.go <<'GO'
package controller

type LLMService struct {
	Spec LLMServiceSpec
}

type LLMServiceSpec struct {
	MinReadyReplicas int
}

func (r *LLMServiceReconciler) isReady(svc *LLMService, readyReplicas int) bool {
	return readyReplicas > 0 && readyReplicas >= svc.Spec.MinReadyReplicas
}
GO
commit "add minimum ready replicas gate"

emit_repo
