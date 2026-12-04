//go:build ignore

// Generates the PNGs the password-reset email links to (brand tile and lock tile), at 3x.
// Run: go run scripts/gen_email_assets.go   (writes tashil_web/web/email/*.png)
package main

import (
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"path/filepath"
)

const (
	scale = 3 // output px per CSS px
	ss    = 4 // supersampling per output px
	out   = "tashil_web/web/email"
)

var (
	primary   = color.NRGBA{0x42, 0x68, 0x34, 0xff}
	container = color.NRGBA{0xd8, 0xe7, 0xcc, 0xff}
	white     = color.NRGBA{0xff, 0xff, 0xff, 0xff}
)

type canvas struct {
	w, h int // in supersampled px
	pix  []color.NRGBA
}

func newCanvas(cssW, cssH int) *canvas {
	w, h := cssW*scale*ss, cssH*scale*ss
	return &canvas{w: w, h: h, pix: make([]color.NRGBA, w*h)}
}

// fill paints every sample for which inside(x, y) (in CSS px) is true.
func (c *canvas) fill(col color.NRGBA, inside func(x, y float64) bool) {
	k := float64(scale * ss)
	for py := 0; py < c.h; py++ {
		for px := 0; px < c.w; px++ {
			if inside((float64(px)+0.5)/k, (float64(py)+0.5)/k) {
				c.pix[py*c.w+px] = col
			}
		}
	}
}

func roundRect(x0, y0, x1, y1, r float64) func(x, y float64) bool {
	return func(x, y float64) bool {
		if x < x0 || x > x1 || y < y0 || y > y1 {
			return false
		}
		cx := math.Min(math.Max(x, x0+r), x1-r)
		cy := math.Min(math.Max(y, y0+r), y1-r)
		return math.Hypot(x-cx, y-cy) <= r
	}
}

func (c *canvas) image() *image.NRGBA {
	ow, oh := c.w/ss, c.h/ss
	img := image.NewNRGBA(image.Rect(0, 0, ow, oh))
	for y := 0; y < oh; y++ {
		for x := 0; x < ow; x++ {
			var r, g, b, a int
			for sy := 0; sy < ss; sy++ {
				for sx := 0; sx < ss; sx++ {
					p := c.pix[(y*ss+sy)*c.w+x*ss+sx]
					r += int(p.R) * int(p.A)
					g += int(p.G) * int(p.A)
					b += int(p.B) * int(p.A)
					a += int(p.A)
				}
			}
			if a > 0 {
				img.SetNRGBA(x, y, color.NRGBA{uint8(r / a), uint8(g / a), uint8(b / a), uint8(a / (ss * ss))})
			}
		}
	}
	return img
}

func save(name string, img image.Image) {
	f, err := os.Create(filepath.Join(out, name))
	if err != nil {
		panic(err)
	}
	defer f.Close()
	if err := png.Encode(f, img); err != nil {
		panic(err)
	}
}

func main() {
	if err := os.MkdirAll(out, 0o755); err != nil {
		panic(err)
	}

	// Brand tile: 46x46, radius 13, three white bars 5 wide (12/19/25 tall, gap 5), bottom-aligned.
	logo := newCanvas(46, 46)
	logo.fill(primary, roundRect(0, 0, 46, 46, 13))
	left, bottom := (46.0-(3*5+2*5))/2, 46.0/2+25.0/2
	for i, h := range []float64{12, 19, 25} {
		x := left + float64(i)*10
		logo.fill(white, roundRect(x, bottom-h, x+5, bottom, 2))
	}
	save("tashil-logo.png", logo.image())

	// Lock tile: 66x66, radius 20, container fill, primary lock glyph.
	lock := newCanvas(66, 66)
	lock.fill(container, roundRect(0, 0, 66, 66, 20))
	lock.fill(primary, roundRect(21, 32, 45, 51, 4)) // body
	lock.fill(primary, func(x, y float64) bool {     // shackle: ring segment above the body
		d := math.Hypot(x-33, y-29)
		return y <= 32 && d <= 9.5 && d >= 6
	})
	lock.fill(container, roundRect(31.2, 37, 34.8, 44, 1.8)) // keyhole
	save("tashil-lock.png", lock.image())
}
