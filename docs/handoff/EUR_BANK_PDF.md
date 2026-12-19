# Manual EUR bank document handoff, 2026-12-19

The manual EUR payout setup screen accepts a bank document as a camera photo,
a gallery photo or a PDF file up to 8 MiB. The server checks the document and
reviews it before the first manual EUR payout.

## Mobile

- The chooser sheet offers Take photo, From gallery and Choose a PDF. It is a
  standard app sheet that stays scrollable above the keyboard and under large
  text.
- Photos use the guarded photo picker. A PDF must have a `.pdf` name, be from
  16 bytes up to 8 MiB, start with `%PDF-` and read inside the same 8 MiB cap
  with the existing guarded bounded read. The 16 byte minimum is checked before
  and after reading.
- A cancelled, oversized or invalid replacement fails before any upload and
  keeps the previous document. The selected PDF file name and path are never
  displayed and never sent.
- A chosen PDF shows a generic PDF selected state, a chosen photo shows its
  preview, and one Replace document button serves both states.
- PDF bytes upload as multipart form field `image` with the generic filename
  `bank_document.pdf` and content type `application/pdf`.
- Choosing a file never uploads. Tapping Submit bank details uploads the
  document once, takes the returned proof reference and sends it with the bank
  profile submission in the same explicit submit flow.

## Server

- The upload and the bank profile submission run the final validation. The
  server requires a plain PDF of at least 16 bytes and at most 8 MiB starting
  with `%PDF-`, refuses scripted or embedded file PDFs, and owns the acceptance
  and review decision.
