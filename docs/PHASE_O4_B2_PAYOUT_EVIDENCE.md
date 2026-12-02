# O4 payout evidence on Backblaze B2

The O4 storage trial on 2026-11-29 confirmed signed writes and reads, denied an
unsigned read, and cleaned up the synthetic object. Backblaze closed the connection
when the application sent `If-None-Match: *`. Its documented S3 write accepts raw
object bytes. [Backblaze Put Object](https://www.backblaze.com/apidocs/s3-put-object)

## Storage contract

The server encrypts the image using the existing evidence reference as authenticated
data. The filename is the SHA-256 of the exact randomized encrypted bytes. The
payout writer checks that the filename matches those bytes before sending a signed
S3 `PutObject`. A competing upload with different bytes gets a different name, and
a retry at the same name can store only the same bytes. B2 can retain more than one
version when a write is retried. [Backblaze bucket versions](https://www.backblaze.com/docs/cloud-storage-s3-compatible-api-bucket-versions)

Crossed cheques and transfer receipts retain their separate prefixes and use the
dedicated private payout credential. The database records the immutable object key
after a successful write. Reads still require the staff capabilities, authenticate
the encrypted image against its evidence reference, check the plaintext size and
digest, and record the existing access audit. Other storage classes use their
existing upload path.

## Evidence

| Rule | Local regression evidence |
| --- | --- |
| B2-compatible writes and transport retries | `test_payout_put_can_replay_only_the_same_bytes_without_an_s3_precondition` checks the exact SDK request for two identical writes. On baseline `9db20f0` it saw the precondition. |
| Preserve previously stored bytes | `test_payout_put_refuses_different_bytes_at_the_same_key` checks that different bytes cannot reach S3 under the same key. The baseline accepted the attempted write. |
| Preserve private evidence binding | `test_payout_evidence_key_identifies_encrypted_bytes` covers both purposes. Separate encrypted copies of the same synthetic image have separate keys, authorized reads return the exact image, and swapping the objects fails authentication. On baseline the key check failed for both purposes. |

169 storage, manual payout, Finance console and payout API tests passed locally
on PostgreSQL. A loopback check with the real SDK captured two identical signed
PUTs without the conditional header. The mismatched body sent no request.
Ruff and the migration consistency check also passed.

The signed live trial tested the provider's plain storage operations. The tests
above exercise the changed application path locally with a simulated object store.
O4 still requires an approved rehearsal using the application's dedicated,
object-scoped credential. The generic `check_object_storage` probe uses a separate
prefix, bucket metadata access and cleanup. Confirm the application credential on
the actual payout object path and use operator access for exact-version cleanup.
[Backblaze S3 application key capabilities](https://www.backblaze.com/docs/cloud-storage-s3-compatible-app-keys)
