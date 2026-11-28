{{/* The accepted workload name is exactly the Argo/Helm release name. */}}
{{- define "platform-library.fullname" -}}
{{- .Release.Name -}}
{{- end -}}

{{/* Add a suffix while retaining a deterministic DNS-label-safe length. */}}
{{- define "platform-library.suffixedName" -}}
{{- $candidate := printf "%s-%s" .root.Release.Name .suffix -}}
{{- if le (len $candidate) 63 -}}
{{- $candidate -}}
{{- else -}}
{{- printf "%s-%s" ($candidate | trunc 54 | trimSuffix "-") ($candidate | sha256sum | trunc 8) -}}
{{- end -}}
{{- end -}}

{{/* Labels shared by every namespaced product object. */}}
{{- define "platform-library.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | quote }}
app.kubernetes.io/name: {{ .Values.placement.product | quote }}
app.kubernetes.io/instance: {{ .Release.Name | quote }}
app.kubernetes.io/version: {{ .Values.release.version | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service | quote }}
platform.example.com/environment: {{ .Values.placement.environment | quote }}
platform.example.com/ring: {{ .Values.placement.ring | quote }}
platform.example.com/cell: {{ .Values.placement.cell | quote }}
platform.example.com/cluster-id: {{ .Values.placement.clusterId | quote }}
platform.example.com/customer: {{ .Values.placement.customer | quote }}
platform.example.com/product: {{ .Values.placement.product | quote }}
platform.example.com/config-version: {{ .Values.configuration.version | quote }}
{{- end -}}

{{/* Stable labels used by Services and workload selectors. */}}
{{- define "platform-library.selectorLabels" -}}
app.kubernetes.io/name: {{ .Values.placement.product | quote }}
app.kubernetes.io/instance: {{ .Release.Name | quote }}
platform.example.com/customer: {{ .Values.placement.customer | quote }}
platform.example.com/product: {{ .Values.placement.product | quote }}
{{- end -}}

{{- define "platform-library.serviceAccountName" -}}
{{- default (include "platform-library.fullname" .) .Values.serviceAccount.name -}}
{{- end -}}
