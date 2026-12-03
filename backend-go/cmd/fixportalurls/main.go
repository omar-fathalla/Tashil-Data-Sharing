// Command fixportalurls is a one-off repair for tenant_profiles documents whose PortalURL still
// points at the old development host (http://localhost:3000/portal/<slug>). It rewrites each
// PortalURL to PUBLIC_BASE_URL + "/portal/<slug>" (default https://www.data.sw-point.com).
//
// Dry run (default) prints the planned changes and writes nothing:
//
//	PROJECT_ID=tashil-data-sharing FIRESTORE_DATABASE='(default)' go run ./cmd/fixportalurls
//
// Apply:
//
//	PROJECT_ID=tashil-data-sharing FIRESTORE_DATABASE='(default)' go run ./cmd/fixportalurls -apply
//
// Only the PortalURL field is updated; documents that already match are left alone. The running
// server keeps its in-memory copy until it restarts (or the profile is next saved).
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"strings"
	"time"

	cloudFirestore "cloud.google.com/go/firestore"
	"google.golang.org/api/iterator"

	"github.com/tashil/data-sharing/backend/internal/config"
	"github.com/tashil/data-sharing/backend/internal/domain"
)

// portalURLField is the Firestore field name of domain.TenantProfile.PortalURL (no firestore tag,
// so the Go field name is used).
const portalURLField = "PortalURL"

type profileDoc struct {
	ID        string
	Slug      string
	PortalURL string
}

type portalFix struct {
	ID   string
	From string
	To   string
}

// planPortalURLFixes returns the documents whose PortalURL differs from base/portal/<slug>.
func planPortalURLFixes(docs []profileDoc, base string) []portalFix {
	var out []portalFix
	for _, d := range docs {
		slug := strings.ToLower(strings.TrimSpace(d.Slug))
		if slug == "" {
			slug = strings.ToLower(strings.TrimSpace(d.ID))
		}
		if slug == "" {
			continue
		}
		want := domain.TenantPortalURL(base, slug)
		if d.PortalURL != want {
			out = append(out, portalFix{ID: d.ID, From: d.PortalURL, To: want})
		}
	}
	return out
}

func main() {
	apply := flag.Bool("apply", false, "write the new PortalURL values (default: dry run)")
	flag.Parse()

	projectID := strings.TrimSpace(os.Getenv("PROJECT_ID"))
	if projectID == "" {
		projectID = "tashil-data-sharing"
	}
	dbID := strings.TrimSpace(os.Getenv("FIRESTORE_DATABASE"))
	if dbID == "" {
		dbID = "(default)"
	}
	base := config.PublicBaseURL(os.Getenv("PUBLIC_BASE_URL"))

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	client, err := cloudFirestore.NewClientWithDatabase(ctx, projectID, dbID)
	if err != nil {
		log.Fatalf("connect to Firestore %s/%s: %v", projectID, dbID, err)
	}
	defer client.Close()

	var docs []profileDoc
	iter := client.Collection("tenant_profiles").Documents(ctx)
	for {
		snap, err := iter.Next()
		if err == iterator.Done {
			break
		}
		if err != nil {
			log.Fatalf("read tenant_profiles: %v", err)
		}
		var p domain.TenantProfile
		if err := snap.DataTo(&p); err != nil {
			log.Fatalf("decode tenant_profiles/%s: %v", snap.Ref.ID, err)
		}
		docs = append(docs, profileDoc{ID: snap.Ref.ID, Slug: p.Slug, PortalURL: p.PortalURL})
	}
	iter.Stop()

	fixes := planPortalURLFixes(docs, base)
	fmt.Printf("tenant_profiles: %d documents, %d to fix (base %s)\n", len(docs), len(fixes), base)
	for _, f := range fixes {
		fmt.Printf("  %s: %q -> %q\n", f.ID, f.From, f.To)
	}
	if !*apply {
		fmt.Println("dry run: nothing written (pass -apply to write)")
		return
	}
	for _, f := range fixes {
		_, err := client.Collection("tenant_profiles").Doc(f.ID).Update(ctx, []cloudFirestore.Update{{Path: portalURLField, Value: f.To}})
		if err != nil {
			log.Fatalf("update tenant_profiles/%s: %v", f.ID, err)
		}
		fmt.Printf("  updated %s\n", f.ID)
	}
}
