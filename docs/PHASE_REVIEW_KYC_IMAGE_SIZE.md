# Bound identity photo uploads and decoding

Resize on selection, bound simultaneous full decodes, and fit accepted photos into the server output budget.

PR #172 passed every check including Schema drift. Covered by TestPhonePhotoFitsAfterBoundedReencoding and TestDecodeLimitHonorsCancellationAndReleasesOnError, plus 26 local widget checks. No live changes.
