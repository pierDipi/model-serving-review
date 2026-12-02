#!/usr/bin/env bash
FIXTURE_NAME="clean-observability"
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
    if reconcileErr != nil {
        status.SetCondition(ModelReady, ConditionFalse, "ReconcileFailed", reconcileErr.Error())
        return
    }
    if !r.modelAvailable() {
        status.SetCondition(ModelReady, ConditionFalse, "ModelUnavailable", "model deployment has no available replicas")
        return
    }
    status.SetCondition(ModelReady, ConditionTrue, "ModelAvailable", "model endpoint is accepting traffic")
}
GO

write_file pkg/controller/route.go <<'GO'
package controller

func (r *Reconciler) reconcileRoute(ctx context.Context, svc *LLMService) error {
    route := routeFor(svc)
    created, err := r.createRouteIfMissing(ctx, route)
    if err != nil {
        r.Recorder.Eventf(svc, eventTypeWarning, "RouteCreationFailed", "failed to create route: %v", err)
        return err
    }
    if created {
        r.Recorder.Event(route, eventTypeNormal, "RouteCreated", "created gateway route")
    }
    return nil
}
GO

write_file pkg/controller/metrics.go <<'GO'
package controller

import "github.com/prometheus/client_golang/prometheus"

var modelRequestsTotal = prometheus.NewCounterVec(
    prometheus.CounterOpts{
        Name: "model_requests_total",
        Help: "Model requests processed by the controller",
    },
    []string{"namespace", "model", "outcome"},
)

func init() {
    prometheus.MustRegister(modelRequestsTotal)
}

func recordModelRequest(namespace, model, outcome string) {
    modelRequestsTotal.WithLabelValues(namespace, model, outcome).Inc()
}
GO

write_file pkg/controller/request_logger.go <<'GO'
package controller

import "context"

func (r *Reconciler) logRequest(ctx context.Context, req Request, model string) {
    logger := logr.FromContext(ctx)
    logger.V(1).Info("authorized request",
        "component", "model-controller",
        "k8s.namespace.name", req.Namespace,
        "k8s.service.name", req.Name,
        "gen_ai.request.model", model,
        "gen_ai.operation.name", "inference",
    )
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
    if condition.Status != ConditionFalse || condition.Reason != "ReconcileFailed" {
        t.Fatalf("failure did not replace the success condition: %#v", condition)
    }
}
GO

write_file pkg/controller/route_test.go <<'GO'
package controller

import "testing"

func TestReconcileRoute_EmitsOnlyCreationEvent(t *testing.T) {
    recorder := newRecordingEventRecorder()
    r := &Reconciler{Client: fakeClientWithRoute(), Recorder: recorder}

    if err := r.reconcileRoute(testContext(), newLLMService()); err != nil {
        t.Fatalf("unexpected error: %v", err)
    }
    if err := r.reconcileRoute(testContext(), newLLMService()); err != nil {
        t.Fatalf("unexpected no-op error: %v", err)
    }

    events := recorder.Events("RouteCreated")
    if len(events) != 1 {
        t.Fatalf("expected exactly one RouteCreated event, got %d", len(events))
    }
}
GO

write_file pkg/controller/metrics_test.go <<'GO'
package controller

import "testing"

func TestRecordModelRequest_UsesDiscriminatingLabels(t *testing.T) {
    recordModelRequest("tenant-a", "model-one", "succeeded")
    recordModelRequest("tenant-a", "model-two", "succeeded")

    values := readCounterVecValues(modelRequestsTotal)
    if values["namespace=tenant-a,model=model-one,outcome=succeeded"] != 1 {
        t.Fatalf("expected one tenant-a/model-one series: %#v", values)
    }
    if values["namespace=tenant-a,model=model-two,outcome=succeeded"] != 1 {
        t.Fatalf("expected one tenant-a/model-two series: %#v", values)
    }
}
GO

write_file pkg/controller/request_logger_test.go <<'GO'
package controller

import "testing"

func TestLogRequest_UsesOTelSemanticSafeKeys(t *testing.T) {
    logger := newCapturingLogger()
    r := &Reconciler{}

    r.logRequest(testContext(), Request{Namespace: "tenant-a", Name: "service"}, "model-one")

    if !logger.HasKeyValues(
        "k8s.namespace.name", "tenant-a",
        "k8s.service.name", "service",
        "gen_ai.request.model", "model-one",
        "gen_ai.operation.name", "inference",
    ) {
        t.Fatal("request log does not use stable OTel semantic-convention keys")
    }
    if logger.HasSecretValue() {
        t.Fatal("request log contained a secret value")
    }
}
GO
commit "add complete observability handling"
emit_repo
