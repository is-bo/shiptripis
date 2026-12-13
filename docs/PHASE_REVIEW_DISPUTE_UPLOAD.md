# Lock a dispute before accepting uploaded evidence

Final status and budget checks share the dispute lock with resolution. A refused upload is removed from private storage.

PR #178 passed every check including Schema drift. 44 dispute tests passed including test_resolution_during_upload_rejects_and_removes_the_photo. No live changes.
