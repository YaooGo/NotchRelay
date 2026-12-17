package adapter

import (
	"fmt"
	"sort"
	"time"

	"github.com/YaooGo/NotchRelay/core/internal/model"
)

// Adapter abstracts reading local session transcripts and token usage for one coding agent.
type Adapter interface {
	Kind() model.AgentKind
	Discover(limit int) ([]model.SessionMeta, error)
	Load(sessionID string) (*model.Session, error)
	Usage(window time.Duration) (*model.UsageSummary, error)
}

// Registry holds all configured adapters keyed by AgentKind.
type Registry struct {
	adapters map[model.AgentKind]Adapter
	order    []model.AgentKind
}

// NewRegistry creates a Registry preserving insertion order.
func NewRegistry(adapters ...Adapter) *Registry {
	r := &Registry{
		adapters: make(map[model.AgentKind]Adapter, len(adapters)),
		order:    make([]model.AgentKind, 0, len(adapters)),
	}
	for _, a := range adapters {
		if a == nil {
			continue
		}
		k := a.Kind()
		if _, exists := r.adapters[k]; !exists {
			r.order = append(r.order, k)
		}
		r.adapters[k] = a
	}
	return r
}

// Get returns the adapter for the given AgentKind.
func (r *Registry) Get(kind model.AgentKind) (Adapter, error) {
	a, ok := r.adapters[kind]
	if !ok {
		return nil, fmt.Errorf("no adapter registered for %q", kind)
	}
	return a, nil
}

// All returns all registered adapters in deterministic order.
func (r *Registry) All() []Adapter {
	out := make([]Adapter, 0, len(r.order))
	for _, k := range r.order {
		out = append(out, r.adapters[k])
	}
	return out
}

// DiscoverAll merges sessions across all registered adapters (or a single agent if filter != ""),
// sorted by UpdatedAt descending.
func (r *Registry) DiscoverAll(filter model.AgentKind, limit int) ([]model.SessionMeta, error) {
	var all []model.SessionMeta
	perAgentLimit := limit
	if perAgentLimit <= 0 {
		perAgentLimit = 50
	}

	var targets []Adapter
	if filter != "" {
		a, err := r.Get(filter)
		if err != nil {
			return nil, err
		}
		targets = []Adapter{a}
	} else {
		targets = r.All()
	}

	for _, a := range targets {
		sessions, err := a.Discover(perAgentLimit)
		if err != nil {
			continue
		}
		all = append(all, sessions...)
	}

	sort.Slice(all, func(i, j int) bool {
		return all[i].UpdatedAt.After(all[j].UpdatedAt)
	})

	if limit > 0 && len(all) > limit {
		all = all[:limit]
	}
	return all, nil
}
