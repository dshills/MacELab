package main

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"os"

	"github.com/dshills/elab/workbench"
)

type ThumbPart struct {
	Kind     string  `json:"k"`
	X        float64 `json:"x"`
	Y        float64 `json:"y"`
	Rotation int     `json:"r,omitempty"`
}

type ThumbWire struct {
	Points [][2]float64 `json:"p"`
}

type ExampleThumb struct {
	ID     string      `json:"id"`
	Bounds [4]float64  `json:"b"`
	Parts  []ThumbPart `json:"parts"`
	Wires  []ThumbWire `json:"wires"`
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: gen-thumbs <output.json>")
		os.Exit(1)
	}
	svc := workbench.New()
	defer svc.Close()

	catalog := workbench.ExampleCatalog()
	out := make(map[string]ExampleThumb, len(catalog))

	for _, ex := range catalog {
		state := svc.Snapshot()
		params, _ := json.Marshal(workbench.ExampleLoadParams{ID: ex.ID, DiscardChanges: true})
		resp := svc.Dispatch(context.Background(), workbench.Request{
			Version:                    1,
			ID:                         "thumb-" + ex.ID,
			Key:                        "thumb-" + ex.ID,
			Command:                    "example.load",
			Params:                     params,
			ExpectedCommandRevision:    &state.CommandRevision,
			ExpectedDocumentGeneration: &state.Document.Generation,
		}, "thumbs")
		if resp.Error != nil {
			continue
		}
		snap := svc.Snapshot()
		graph := workbench.Graph{Components: snap.Components, Wires: snap.Wires, Sheets: snap.Sheets}.SheetDrawing(snap.ActiveSheet).VisibleGraph()

		minX, minY := math.Inf(1), math.Inf(1)
		maxX, maxY := math.Inf(-1), math.Inf(-1)
		extend := func(x, y float64) {
			if x < minX {
				minX = x
			}
			if y < minY {
				minY = y
			}
			if x > maxX {
				maxX = x
			}
			if y > maxY {
				maxY = y
			}
		}

		parts := make([]ThumbPart, 0, len(graph.Components))
		for _, p := range graph.Components {
			parts = append(parts, ThumbPart{Kind: p.Kind, X: p.Position.X, Y: p.Position.Y, Rotation: p.Rotation})
			l, r, t, b := workbench.BodyBounds(p)
			extend(l-20, t-20)
			extend(r+20, b+20)
		}

		wires := make([]ThumbWire, 0, len(graph.Wires))
		for _, w := range graph.Wires {
			pts := workbench.WirePath(graph, w)
			if len(pts) < 2 {
				continue
			}
			arr := make([][2]float64, len(pts))
			for i, pt := range pts {
				arr[i] = [2]float64{pt.X, pt.Y}
				extend(pt.X, pt.Y)
			}
			wires = append(wires, ThumbWire{Points: arr})
		}

		if math.IsInf(minX, 0) {
			minX, minY, maxX, maxY = -200, -140, 200, 140
		}
		out[ex.ID] = ExampleThumb{
			ID:     ex.ID,
			Bounds: [4]float64{minX, minY, maxX, maxY},
			Parts:  parts,
			Wires:  wires,
		}
	}

	data, err := json.Marshal(out)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	if err := os.WriteFile(os.Args[1], data, 0644); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	fmt.Printf("Generated %d example thumbnails (%d bytes)\n", len(out), len(data))
}
