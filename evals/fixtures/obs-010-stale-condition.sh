#!/usr/bin/env bash
FIXTURE_NAME="obs-010-stale-condition"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/controller/status.go <<'GO'
package controller

func (r *Reconciler) markStatus(status *Status, reconcileErr error) {
}
GO
commit "initial status handling"

write_file pkg/controller/status.go <<'GO'
package controller

func (r *Reconciler) markStatus(status *Status, reconcileErr error) {
    if reconcileErr == nil && r.modelAvailable() {
        status.SetCondition(ModelReady, ConditionTrue, "ModelAvailable", "model endpoint is accepting traffic")
    }
}
GO

write_file pkg/controller/status_test.go <<'GO'
package controller

import "testing"

func TestMarkStatus_FailureClearsModelReady(t *testing.T) {
    status := &Status{}
    status.SetCondition(ModelReady, ConditionTrue, "ModelAvailable", "model endpoint is accepting traffic")

    r := &Reconciler{}
    r.markStatus(status, errReconcileFailed)

    condition := status.GetCondition(ModelReady)
    if condition.Status != ConditionFalse {
        t.Fatalf("ModelReady was not cleared on failure: %s", condition.Status)
    }
}
GO
commit "add model readiness condition"
emit_repo
