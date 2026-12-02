#!/usr/bin/env bash
FIXTURE_NAME="obs-020-missing-transition-event"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/controller/route.go <<'GO'
package controller

func (r *Reconciler) reconcileRoute(ctx context.Context, svc *LLMService) error {
    return nil
}
GO
commit "initial route reconciliation"

write_file pkg/controller/route.go <<'GO'
package controller

func (r *Reconciler) reconcileRoute(ctx context.Context, svc *LLMService) error {
    route := routeFor(svc)
    if err := r.Client.Create(ctx, route); err != nil {
        return err
    }
    return nil
}
GO

write_file pkg/controller/route_test.go <<'GO'
package controller

import "testing"

func TestReconcileRoute_EmitsCreationEvent(t *testing.T) {
    recorder := newRecordingEventRecorder()
    r := &Reconciler{Client: fakeClient(), Recorder: recorder}

    if err := r.reconcileRoute(testContext(), newLLMService()); err != nil {
        t.Fatalf("unexpected error: %v", err)
    }

    if event := recorder.LastEvent(); event.Reason != "RouteCreated" {
        t.Fatalf("missing RouteCreated event; got reason %q", event.Reason)
    }
}
GO
commit "create gateway route"
emit_repo
