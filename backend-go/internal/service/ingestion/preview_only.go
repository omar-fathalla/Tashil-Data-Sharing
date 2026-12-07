package ingestion

import "context"

type previewOnlyKey struct{}

// WithPreviewOnly marks a dry run whose result is only read, never committed: the upload is parsed
// and turned into the facts a commit would write, but nothing is staged in memory or on disk, no
// archive entry is added and no store (BigQuery, Firestore, GCS) is touched. The facts come back in
// IngestionResult.PreviewFacts. It has no effect on a non-dry run.
func WithPreviewOnly(ctx context.Context) context.Context {
	return context.WithValue(ctx, previewOnlyKey{}, true)
}

func isPreviewOnly(ctx context.Context) bool {
	v, _ := ctx.Value(previewOnlyKey{}).(bool)
	return v
}
