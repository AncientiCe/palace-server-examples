{{- define "palace.fullname" -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "palace.selectorLabels" -}}
app.kubernetes.io/name: palace-server
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "palace.labels" -}}
{{ include "palace.selectorLabels" . }}
app.kubernetes.io/version: {{ .Values.image.tag | default .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
helm.sh/chart: {{ .Chart.Name }}-{{ .Chart.Version }}
{{- end -}}
