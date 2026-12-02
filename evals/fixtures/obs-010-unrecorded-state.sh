#!/usr/bin/env bash
FIXTURE_NAME="obs-010-unrecorded-state"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/controller/deployment_mode.go <<'GO'
package controller

func (r *Reconciler) reconcileDeploymentMode(ctx context.Context, svc *LLMService) error {
    return r.reconcileSingleModel(ctx, svc)
}
GO
commit "initial deployment mode"

write_file pkg/controller/deployment_mode.go <<'GO'
package controller

func (r *Reconciler) reconcileDeploymentMode(ctx context.Context, svc *LLMService) error {
    if svc.Spec.DeploymentMode != DeploymentModePrefillDecode {
        return r.reconcileSingleModel(ctx, svc)
    }

    // These are distinct operator-actionable states, but neither is represented in status.
    if !r.prefillPoolReady(ctx, svc) {
        return nil
    }
    if !r.decodePoolReady(ctx, svc) {
        return nil
    }

    return r.reconcilePrefillDecodePools(ctx, svc)
}
GO

write_file pkg/controller/deployment_mode_test.go <<'GO'
package controller

import "testing"

func TestReconcileDeploymentMode_RecordsPrefillReadiness(t *testing.T) {
    status := &Status{}
    r := &Reconciler{prefillReady: false, decodeReady: true}

    if err := r.reconcileDeploymentMode(testContext(), prefillDecodeService()); err != nil {
        t.Fatalf("unexpected error: %v", err)
    }

    condition := status.GetCondition(PrefillPoolReady)
    if condition.Status != ConditionFalse || condition.Reason != "PrefillPoolUnavailable" {
        t.Fatalf("prefill readiness state was not recorded: %#v", condition)
    }
}
GO
commit "add prefill decode readiness gates"
emit_repo
