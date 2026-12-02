#!/usr/bin/env bash
FIXTURE_NAME="obs-030-missing-metric-labels"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/controller/metrics.go <<'GO'
package controller

func recordModelRequest(namespace, model string) {
}
GO
commit "initial request recording"

write_file pkg/controller/metrics.go <<'GO'
package controller

import "github.com/prometheus/client_golang/prometheus"

var modelRequestsTotal = prometheus.NewCounter(prometheus.CounterOpts{
    Name: "model_requests_total",
    Help: "Model requests processed by the controller",
})

func init() {
    prometheus.MustRegister(modelRequestsTotal)
}

func recordModelRequest(namespace, model string) {
    modelRequestsTotal.Inc()
}
GO

write_file pkg/controller/metrics_test.go <<'GO'
package controller

import "testing"

func TestRecordModelRequest_DistinguishesModels(t *testing.T) {
    recordModelRequest("tenant-a", "model-one")
    recordModelRequest("tenant-a", "model-two")

    values := readCounterValues(modelRequestsTotal, "namespace", "model")
    if values["namespace=tenant-a,model=model-one"] != 1 {
        t.Fatalf("expected tenant-a/model-one to have its own series: %#v", values)
    }
}
GO
commit "add model request counter"
emit_repo
