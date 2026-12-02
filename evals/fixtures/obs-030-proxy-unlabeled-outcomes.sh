#!/usr/bin/env bash
FIXTURE_NAME="obs-030-proxy-unlabeled-outcomes"
source "$(dirname "$0")/common.sh"
init_repo

write_file pkg/proxy/forwarder.go <<'GO'
package proxy

func (p *Proxy) Forward(req *Request, backend *Backend) (*Response, error) {
    return p.Upstream.Forward(req, backend)
}
GO
commit "initial proxy forwarding"

write_file pkg/proxy/forwarder.go <<'GO'
package proxy

import "github.com/prometheus/client_golang/prometheus"

var requestsTotal = prometheus.NewCounter(prometheus.CounterOpts{
    Name: "proxy_requests_total",
    Help: "Requests forwarded by the AI gateway proxy",
})

func init() {
    prometheus.MustRegister(requestsTotal)
}

func (p *Proxy) Forward(req *Request, backend *Backend) (*Response, error) {
    response, err := p.Upstream.Forward(req, backend)
    if err != nil {
        requestsTotal.Inc()
        return nil, err
    }
    requestsTotal.Inc()
    return response, nil
}
GO

write_file pkg/proxy/forwarder_test.go <<'GO'
package proxy

import "testing"

func TestForward_DistinguishesRoutingAndOutcome(t *testing.T) {
    proxy := newTestProxy(t)

    if _, err := proxy.Forward(requestFor("tenant-a", "/v1/models", "model-one"), backend("model-one")); err != nil {
        t.Fatalf("unexpected error: %v", err)
    }
    if _, err := proxy.Forward(requestFor("tenant-a", "/v1/models", "model-two"), backend("model-two")); err == nil {
        t.Fatal("expected upstream failure")
    }

    values := readCounterValues(requestsTotal, "namespace", "route", "backend", "outcome")
    if values["namespace=tenant-a,route=/v1/models,backend=model-one,outcome=succeeded"] != 1 {
        t.Fatalf("expected a distinct successful model-one series: %#v", values)
    }
    if values["namespace=tenant-a,route=/v1/models,backend=model-two,outcome=failed"] != 1 {
        t.Fatalf("expected a distinct failed model-two series: %#v", values)
    }
}
GO
commit "add proxy request counter"
emit_repo
