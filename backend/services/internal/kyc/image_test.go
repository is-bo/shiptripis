package kyc

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"hash/crc32"
	"image"
	"image/color"
	stdjpeg "image/jpeg"
	"image/png"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

// Synthetic TIFF with orientation and a GPS directory for 10 degrees 20 minutes 30 seconds north.
func cameraExif(order binary.ByteOrder, orientation uint16) []byte {
	raw := make([]byte, 92)
	copy(raw, "II")
	if order == binary.BigEndian {
		copy(raw, "MM")
	}
	order.PutUint16(raw[2:], 42)
	order.PutUint32(raw[4:], 8)
	order.PutUint16(raw[8:], 2)
	order.PutUint16(raw[10:], 0x0112)
	order.PutUint16(raw[12:], 3)
	order.PutUint32(raw[14:], 1)
	order.PutUint16(raw[18:], orientation)
	order.PutUint16(raw[22:], 0x8825)
	order.PutUint16(raw[24:], 4)
	order.PutUint32(raw[26:], 1)
	order.PutUint32(raw[30:], 38)
	order.PutUint16(raw[38:], 2)
	order.PutUint16(raw[40:], 1)
	order.PutUint16(raw[42:], 2)
	order.PutUint32(raw[44:], 2)
	raw[48] = 'N'
	order.PutUint16(raw[52:], 2)
	order.PutUint16(raw[54:], 5)
	order.PutUint32(raw[56:], 3)
	order.PutUint32(raw[60:], 68)
	for i, n := range []uint32{10, 20, 30} {
		order.PutUint32(raw[68+8*i:], n)
		order.PutUint32(raw[72+8*i:], 1)
	}
	return raw
}

func pngChunk(name string, data []byte) []byte {
	chunk := binary.BigEndian.AppendUint32(nil, uint32(len(data)))
	chunk = append(chunk, name...)
	chunk = append(chunk, data...)
	return binary.BigEndian.AppendUint32(chunk, crc32.ChecksumIEEE(chunk[4:]))
}

func insertAfter(raw []byte, offset int, data []byte) []byte {
	return append(append(raw[:offset:offset], data...), raw[offset:]...)
}

func TestSubmit_StoresOnlyUprightPixels(t *testing.T) {
	// A dark left half and light right half make camera rotation observable.
	source := image.NewGray(image.Rect(0, 0, 32, 16))
	for y := range 16 {
		for x := 16; x < 32; x++ {
			source.SetGray(x, y, color.Gray{Y: 255})
		}
	}
	var jpg, pngData bytes.Buffer
	if err := stdjpeg.Encode(&jpg, source, nil); err != nil {
		t.Fatal(err)
	}
	if err := png.Encode(&pngData, source); err != nil {
		t.Fatal(err)
	}
	exif := append([]byte("Exif\x00\x00"), cameraExif(binary.LittleEndian, 6)...)
	app1 := binary.BigEndian.AppendUint16([]byte{0xff, 0xe1}, uint16(len(exif)+2))
	photo := insertAfter(jpg.Bytes(), 2, append(app1, exif...))
	photo = append(photo, "private-trailer"...)
	chunks := pngChunk("eXIf", cameraExif(binary.BigEndian, 8))
	chunks = append(chunks, pngChunk("tEXt", []byte("Comment\x00private-camera"))...)
	scan := insertAfter(pngData.Bytes(), 33, chunks) // after IHDR

	store := &fakeStore{}
	rec := &stubRecorder{out: RecordSubmissionOutput{SubmissionID: 7, Created: true, Status: StatusPending}}
	h := newHandler(store, rec)
	h.Validator = testValidator(t)
	parts := []imagePart{
		{fieldFront, "other.png", "image/png", photo},
		{fieldBack, "other.jpg", "image/jpeg", scan},
		{fieldSelfie, "selfie.jpg", "image/jpeg", photo},
	}
	rr := httptest.NewRecorder()
	h.handleSubmit(rr, multipartReq(t, accessToken(t, 42), string(DocumentIDCard), validIdemKey, parts))
	if rr.Code != http.StatusCreated || len(store.puts) != 3 {
		t.Fatalf("status=%d uploads=%d response=%s", rr.Code, len(store.puts), rr.Body)
	}
	for _, put := range store.puts {
		for _, tag := range []string{"Exif", "eXIf", "tEXt", "private-"} {
			if bytes.Contains(put.body, []byte(tag)) {
				t.Errorf("stored %s still contains %q", put.key, tag)
			}
		}
		img, format, err := image.Decode(bytes.NewReader(put.body))
		if err != nil || img.Bounds() != image.Rect(0, 0, 16, 32) {
			t.Fatalf("stored %s is not a rotated, decodable image: %v", put.key, err)
		}
		if put.contentType != "image/"+format || !strings.HasSuffix(put.key, allowedContentTypes[put.contentType]) {
			t.Errorf("stored key %s, type %s, bytes %s disagree", put.key, put.contentType, format)
		}
		top, _, _, _ := img.At(8, 4).RGBA()
		bottom, _, _, _ := img.At(8, 28).RGBA()
		if put.key == rec.gotIn.BackImageKey {
			if format != "png" || top < 60000 || bottom > 1000 {
				t.Error("PNG should rotate counterclockwise")
			}
		} else if format != "jpeg" || top > 1000 || bottom < 60000 {
			t.Error("JPEG should rotate clockwise")
		}
	}
}

func TestCameraOrientations(t *testing.T) {
	src := image.NewGray(image.Rect(0, 0, 3, 2))
	copy(src.Pix, "abcdef")
	for i, want := range []string{"abcdef", "cbafed", "fedcba", "defabc", "adbecf", "daebfc", "fcebda", "cfbead"} {
		im := uprightImage{src, uint16(i + 1)}
		var got []byte
		for y := range im.Bounds().Dy() {
			for x := range im.Bounds().Dx() {
				r, _, _, _ := im.At(x, y).RGBA()
				got = append(got, byte(r>>8))
			}
		}
		if string(got) != want {
			t.Errorf("orientation %d: got %q, want %q", i+1, got, want)
		}
	}
}

func TestPNGFlattensHiddenColorsAndIgnoresInvalidExifOffsets(t *testing.T) {
	src := image.NewNRGBA(image.Rect(0, 0, 2, 1))
	src.SetNRGBA(0, 0, color.NRGBA{R: 200, A: 0})
	src.SetNRGBA(1, 0, color.NRGBA{R: 40, G: 90, B: 120, A: 255})
	var buf bytes.Buffer
	if err := png.Encode(&buf, src); err != nil {
		t.Fatal(err)
	}
	tiff := cameraExif(binary.LittleEndian, 6)
	binary.LittleEndian.PutUint32(tiff[4:], 0xffffffff)
	raw := insertAfter(buf.Bytes(), 33, pngChunk("eXIf", tiff))
	clean, err := normalizedImage(raw, "png")
	if err != nil {
		t.Fatal(err)
	}
	img, err := png.Decode(clean)
	if err != nil {
		t.Fatal(err)
	}
	if got := color.NRGBAModel.Convert(img.At(0, 0)); got != (color.NRGBA{255, 255, 255, 255}) {
		t.Errorf("transparent pixel was not flattened onto white: %v", got)
	}
	if img.Bounds() != src.Bounds() || color.NRGBAModel.Convert(img.At(1, 0)) != src.At(1, 0) {
		t.Error("malformed EXIF changed the visible document")
	}
}

func TestImageBoundsAndAnimation(t *testing.T) {
	var one, wide bytes.Buffer
	if err := png.Encode(&one, image.NewGray(image.Rect(0, 0, 1, 1))); err != nil {
		t.Fatal(err)
	}
	if err := png.Encode(&wide, image.NewGray(image.Rect(0, 0, 16385, 1))); err != nil {
		t.Fatal(err)
	}
	animated := insertAfter(one.Bytes(), 33, pngChunk("acTL", []byte{0, 0, 0, 2, 0, 0, 0, 0}))
	for _, raw := range [][]byte{animated, wide.Bytes()} {
		if _, err := normalizedImage(raw, "png"); !errors.Is(err, errBadContent) {
			t.Fatalf("unexpected rejection: %v", err)
		}
	}
	var out imageBuffer
	if _, err := out.Write(make([]byte, MaxImageBytes+1)); !errors.Is(err, errBadSize) || out.buf.Len() != 0 {
		t.Fatalf("over-limit data written: %v", err)
	}
}

func TestPhonePhotoFitsAfterBoundedReencoding(t *testing.T) {
	photo := image.NewGray(image.Rect(0, 0, 3600, 3000))
	_, _ = rand.NewChaCha8([32]byte{}).Read(photo.Pix)
	var raw bytes.Buffer
	if err := stdjpeg.Encode(&raw, photo, &stdjpeg.Options{Quality: 80}); err != nil {
		t.Fatal(err)
	}
	if raw.Len() < 6<<20 || int64(raw.Len()) > MaxImageBytes {
		t.Fatalf("invalid phone fixture size %d", raw.Len())
	}
	original, err := stdjpeg.Decode(bytes.NewReader(raw.Bytes()))
	if err != nil {
		t.Fatal(err)
	}
	if err := stdjpeg.Encode(&imageBuffer{}, original, &stdjpeg.Options{Quality: 95}); !errors.Is(err, errBadSize) {
		t.Fatalf("expected the first encode to overflow, got %v", err)
	}
	clean, err := normalizeUpload(t.Context(), raw.Bytes(), "jpeg")
	if err != nil || clean.Size() > MaxImageBytes {
		t.Fatalf("photo did not fit: %v", err)
	}
	config, err := stdjpeg.DecodeConfig(clean)
	if err != nil || config.Width != 3600 || config.Height != 3000 {
		t.Fatalf("lost resolution: %v %v", config, err)
	}
}

func TestDecodeLimitHonorsCancellationAndReleasesOnError(t *testing.T) {
	decodeSlot <- struct{}{}
	ctx, cancel := context.WithCancel(t.Context())
	cancel()
	_, err := normalizeUpload(ctx, nil, "jpeg")
	<-decodeSlot
	if !errors.Is(err, context.Canceled) {
		t.Fatalf("busy decoder did not honor cancellation: %v", err)
	}
	if _, err := normalizeUpload(t.Context(), nil, "jpeg"); !errors.Is(err, errBadContent) || len(decodeSlot) != 0 {
		t.Fatalf("malformed upload held a decode slot: %v", err)
	}
}
