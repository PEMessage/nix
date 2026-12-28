package natderper

import (
	"encoding/json"
	"os"
	"path/filepath"
	"sync"
	"time"
)

type State struct {
	mu   sync.RWMutex
	path string
	mode os.FileMode
	data map[string]any
}

func NewState(path string, mode os.FileMode) *State {
	return &State{
		path: path,
		mode: mode,
		data: make(map[string]any),
	}
}

func (s *State) Initialize(data map[string]any) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.data = deepCopyMap(data)
	return s.writeLocked()
}

func (s *State) Update(changes map[string]any) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	for k, v := range changes {
		s.data[k] = deepCopy(v)
	}
	return s.writeLocked()
}

func (s *State) Get(key string) any {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return deepCopy(s.data[key])
}

func (s *State) Snapshot() map[string]any {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return deepCopyMap(s.data)
}

func (s *State) Unlink() {
	_ = os.Remove(s.path)
}

func (s *State) writeLocked() error {
	parent := filepath.Dir(s.path)
	if parent != "" && parent != "." {
		if err := os.MkdirAll(parent, 0o755); err != nil {
			return err
		}
	}
	data := deepCopyMap(s.data)
	data["updated_at"] = time.Now().UTC().Format(time.RFC3339Nano)
	encoded, err := json.MarshalIndent(data, "", "  ")
	if err != nil {
		return err
	}
	encoded = append(encoded, '\n')

	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, encoded, s.mode); err != nil {
		return err
	}
	if err := os.Chmod(tmp, s.mode); err != nil {
		return err
	}
	return os.Rename(tmp, s.path)
}

func deepCopyMap(m map[string]any) map[string]any {
	if m == nil {
		return nil
	}
	out := make(map[string]any, len(m))
	for k, v := range m {
		out[k] = deepCopy(v)
	}
	return out
}

func deepCopy(v any) any {
	switch x := v.(type) {
	case map[string]any:
		return deepCopyMap(x)
	case []any:
		out := make([]any, len(x))
		for i, e := range x {
			out[i] = deepCopy(e)
		}
		return out
	default:
		return v
	}
}
