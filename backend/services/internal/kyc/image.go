package kyc

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"image"
	"image/color"
	stdjpeg "image/jpeg"
	"image/png"
)

// A single 48 MP decoding can consume hundreds of MiB. Share the slot across
// members and release it before storage I/O.
var decodeSlot = make(chan struct{}, 1)

func normalizeUpload(ctx context.Context, raw []byte, format string) (*bytes.Reader, error) {
	select {
	case decodeSlot <- struct{}{}:
		defer func() { <-decodeSlot }()
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	return normalizedImage(raw, format)
}

// normalizedImage preserves the document format. Only decoded pixels
// cross the storage boundary, never metadata, thumbnails or trailing data.
func normalizedImage(raw []byte, format string) (*bytes.Reader, error) {
	cfg, actual, err := image.DecodeConfig(bytes.NewReader(raw))
	if err != nil || actual != format || cfg.Width <= 0 || cfg.Height <= 0 ||
		int64(cfg.Width)*int64(cfg.Height) > MaxImagePixels {
		return nil, errBadContent
	}
	// The area limit alone would allow a single multi-million-pixel PNG row.
	const maxSide = 16384
	if cfg.Width > maxSide || cfg.Height > maxSide {
		return nil, errBadContent
	}

	orientation, err := imageOrientation(raw, format)
	if err != nil {
		return nil, err
	}
	src, actual, err := image.Decode(bytes.NewReader(raw))
	if err != nil || actual != format || src.Bounds() != image.Rect(0, 0, cfg.Width, cfg.Height) {
		return nil, errBadContent
	}

	// A view avoids a second full-size bitmap for rotated documents. PNGs
	// always use the view to flatten transparency and drop unused palette data.
	if format == "png" || orientation != 1 {
		src = uprightImage{src, orientation}
	}
	var out imageBuffer
	// Try a lower JPEG quality on the same pixels before reducing resolution.
	// Retry only on our byte limit and reuse the bounded output allocation.
	quality := 95
	for {
		out.buf.Reset()
		if format == "png" {
			err = png.Encode(&out, src)
		} else {
			err = stdjpeg.Encode(&out, src, &stdjpeg.Options{Quality: quality})
		}
		if err == nil {
			return bytes.NewReader(out.buf.Bytes()), nil
		}
		if !errors.Is(err, errBadSize) {
			return nil, err
		}
		if format == "jpeg" && quality > 75 {
			quality -= 10
			continue
		}
		src = halfImage{src}
	}
}

// Sample a smaller view of the oriented image without another full bitmap.
type halfImage struct{ image.Image }

func (im halfImage) Bounds() image.Rectangle {
	b := im.Image.Bounds()
	return image.Rect(0, 0, (b.Dx()+1)/2, (b.Dy()+1)/2)
}

func (im halfImage) At(x, y int) color.Color { return im.Image.At(2*x, 2*y) }

// Enforce the cap during encoding. The seekable storage path relies on the
// caller to do this, and a small input can produce a much larger output.
type imageBuffer struct {
	buf bytes.Buffer
}

func (b *imageBuffer) Write(p []byte) (int, error) {
	if int64(len(p)+b.buf.Len()) > MaxImageBytes {
		return 0, errBadSize
	}
	return b.buf.Write(p)
}

type uprightImage struct {
	src         image.Image
	orientation uint16
}

func (im uprightImage) ColorModel() color.Model { return color.RGBAModel }
func (im uprightImage) Opaque() bool            { return true }

func (im uprightImage) Bounds() image.Rectangle {
	b := im.src.Bounds()
	if im.orientation >= 5 {
		return image.Rect(0, 0, b.Dy(), b.Dx())
	}
	return b
}

func (im uprightImage) At(x, y int) color.Color {
	// Map an output coordinate back to the original camera pixels.
	if im.orientation >= 5 {
		x, y = y, x
	}
	switch im.orientation {
	case 2, 3, 7, 8:
		x = im.src.Bounds().Dx() - 1 - x
	}
	switch im.orientation {
	case 3, 4, 6, 7:
		y = im.src.Bounds().Dy() - 1 - y
	}
	r, g, b, a := im.src.At(x, y).RGBA()
	white := 0xffff - a
	return color.RGBA{R: byte((r + white) >> 8), G: byte((g + white) >> 8), B: byte((b + white) >> 8), A: 255}
}

// Read only the orientation from a JPEG APP1 or PNG eXIf chunk. The standard
// decoders verify the image itself but silently show the first frame of APNG.
func imageOrientation(raw []byte, format string) (uint16, error) {
	if format == "png" {
		orientation := uint16(1)
		for p := raw[8:]; len(p) >= 12; {
			n := binary.BigEndian.Uint32(p)
			if n > uint32(len(p)-12) {
				return 0, errBadContent
			}
			switch string(p[4:8]) {
			case "acTL", "fcTL", "fdAT":
				return 0, errBadContent
			case "eXIf":
				orientation = exifOrientation(p[8 : 8+n])
			case "IEND":
				return orientation, nil
			}
			p = p[12+n:]
		}
		return 0, errBadContent
	}

	// APP1 precedes the compressed scan. Do not interpret image data as tags.
	for p := raw[2:]; len(p) >= 4 && p[0] == 0xff; {
		if p[1] == 0xff { // marker padding
			p = p[1:]
			continue
		}
		if p[1] == 0xda || p[1] == 0xd9 {
			break
		}
		n := int(binary.BigEndian.Uint16(p[2:4]))
		if n < 2 || n > len(p)-2 {
			return 0, errBadContent
		}
		if p[1] == 0xe1 && bytes.HasPrefix(p[4:2+n], []byte("Exif\x00\x00")) {
			return exifOrientation(p[10 : 2+n]), nil
		}
		p = p[2+n:]
	}
	return 1, nil
}

// EXIF orientation is one inline SHORT in TIFF's first directory. Ignore
// malformed optional metadata and never follow GPS, thumbnail or other links.
func exifOrientation(tiff []byte) uint16 {
	if len(tiff) < 8 {
		return 1
	}
	var order binary.ByteOrder
	switch string(tiff[:4]) {
	case "II*\x00":
		order = binary.LittleEndian
	case "MM\x00*":
		order = binary.BigEndian
	default:
		return 1
	}
	offset := order.Uint32(tiff[4:8])
	if offset < 8 || offset > uint32(len(tiff)-2) {
		return 1
	}
	dir := tiff[offset:]
	count := order.Uint16(dir)
	for entries := dir[2:]; count > 0 && len(entries) >= 12; entries = entries[12:] {
		count--
		if order.Uint16(entries) == 0x0112 && order.Uint16(entries[2:]) == 3 && order.Uint32(entries[4:]) == 1 {
			if value := order.Uint16(entries[8:]); value >= 1 && value <= 8 {
				return value
			}
		}
	}
	return 1
}
