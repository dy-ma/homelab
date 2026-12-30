# Services dashboards

One dashboard per service shares a folder and a Services menu. Keep the
stable UIDs when editing links or panels. The data source UID is
`prometheus`. The dashboard sidecar watches a single ConfigMap in the
monitoring namespace. Remove a dashboard by removing its file from that
ConfigMap. Changes made in Grafana are ephemeral.

## Sources and changes

These are curated local versions. They do not fetch remote content at
runtime. The panels use native Grafana visualizations, aggregate both
ingress replicas and omit selectors for other clusters.

- [Blocky](blocky.json) reports reachable replicas and filtering status.
  It shows the largest entry count per list across replicas and aggregates
  response counts without client labels. Traffic panels need client queries.
- [UCI](uci.json) discovers engines from `uci_searches_total` and
  `lichess_lookup_success`. Engine, Version, Game type and Time control filter
  search panels. The latter two default to **All** to include older series
  without these labels. See the [bridge guide](../../../../apps/miso/README.md)
  for the per-game labels.
  The profile link and first row follow the selected engine's Lichess account.
  Grafana reads one `lichess_account` per engine from the [account exporter's](../../../../apps/miso/lichess-exporter.yaml)
  Prometheus target labels. The exporter polls public data independently
  of the bridge. Container panels stay scoped to Miso.
  The bridge container includes the engine and proxy. The collector runs
  as a restartable init container.
- [Traefik Kubernetes](https://github.com/traefik/traefik/blob/v3.6.0/contrib/grafana/traefik-kubernetes.json)
  is adapted under the [MIT license](LICENSE-Traefik). The reduced view
  focuses on traffic, errors and latency.
- [Flux Cluster Stats](https://github.com/fluxcd/flux2-monitoring-example/blob/7ab65dc8b90f7a6751d88f18bbb4e1bee33bf334/monitoring/configs/dashboards/cluster.json)
  is adapted under [Apache 2.0](LICENSE-Apache-2.0). It combines readiness
  for the three watched resource kinds and shows controller activity.
- [Authelia simple](https://github.com/authelia/authelia/blob/v4.39.28/examples/grafana-dashboards/simple.json)
  is adapted under [Apache 2.0](LICENSE-Apache-2.0), copyright 2026 Authelia.
  Counts restart with the portal. Event graphs appear after a corresponding
  sign-in attempt. A remembered session may produce no factor events.
- The local MetalLB view draws on the [community Layer 2 dashboard](https://grafana.com/grafana/dashboards/20162-metallb/).
  It covers announcements and available addresses without BGP panels.
- The local cert-manager view uses [controller metrics](https://cert-manager.io/docs/devops-tips/prometheus-metrics/)
  for readiness, expiration and renewal. Check both public and internal issuers.
- The local [Trivy dashboard](trivy.json) uses the operator's summary and
  vulnerability ID metrics. Keep its UID and severity selector in sync with
  the [Discord alert link](../../trivy/monitoring.yaml). The workload table
  uses kube-state-metrics for desired ReplicaSet counts and retains reports
  when that information is unavailable.

## Verification

Build the monitoring layer and validate each panel expression against
Prometheus before publishing. Confirm one dashboard per file in Services
and check the corresponding PodMonitor jobs in Prometheus. Check for stale
dashboard UIDs and changed metric labels during upgrades. Flux substitutes
braced environment variables in this layer, so avoid unescaped dollar-brace
placeholders in dashboard JSON.
