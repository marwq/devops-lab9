{{- define "app.fullname" -}}
{{- printf "%s-app" .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "app.labels" -}}
app.kubernetes.io/name: flask-app
app.kubernetes.io/instance: {{ .Release.Name }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "app.selectorLabels" -}}
app.kubernetes.io/name: flask-app
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "app.dbHost" -}}
{{- printf "%s-postgres" .Release.Name -}}
{{- end -}}
