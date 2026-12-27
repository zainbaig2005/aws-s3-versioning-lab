import contextlib
import io
import json
import os
import unittest
from pathlib import Path
from unittest.mock import patch

from src.lambda_function import lambda_handler


class VersioningRemediatorTest(unittest.TestCase):
    def setUp(self):
        fixture = Path(__file__).parent / "fixtures" / "create-bucket.json"
        self.event = json.loads(fixture.read_text())
        self.bucket = self.event["detail"]["requestParameters"]["bucketName"]
        self.account = self.event["account"]
        environment = {
            "LAB_ACCOUNT_ID": self.account,
            "LAB_BUCKET": self.bucket,
            "AWS_REGION": self.event["region"],
        }
        stack = contextlib.ExitStack()
        self.addCleanup(stack.close)
        stack.enter_context(patch.dict(os.environ, environment))
        self.client = stack.enter_context(patch("src.lambda_function.s3_client"))
        self.s3 = self.client.return_value
        self.logs = stack.enter_context(contextlib.redirect_stdout(io.StringIO()))

    def test_enables_versioning_and_correlates_the_log(self):
        self.s3.get_bucket_versioning.return_value = {}

        result = lambda_handler(self.event, None)

        self.s3.get_bucket_versioning.assert_called_once_with(
            Bucket=self.bucket, ExpectedBucketOwner=self.account
        )
        self.s3.put_bucket_versioning.assert_called_once_with(
            Bucket=self.bucket,
            ExpectedBucketOwner=self.account,
            VersioningConfiguration={"Status": "Enabled"},
        )
        self.assertEqual(result["action"], "enabled_versioning")
        self.assertEqual(result["previous_status"], "Unversioned")
        self.assertEqual(result["cloudtrail_event_id"], self.event["detail"]["eventID"])
        self.assertEqual(result["cloudtrail_event_time"], self.event["detail"]["eventTime"])
        self.assertEqual(json.loads(self.logs.getvalue()), result)

    def test_duplicate_delivery_after_success_does_not_write_again(self):
        self.s3.get_bucket_versioning.side_effect = [{}, {"Status": "Enabled"}]

        self.assertEqual(lambda_handler(self.event, None)["action"], "enabled_versioning")
        self.assertEqual(lambda_handler(self.event, None)["action"], "already_enabled")
        self.assertEqual(self.s3.put_bucket_versioning.call_count, 1)

    def test_ignores_other_bucket(self):
        self.event["detail"]["requestParameters"]["bucketName"] = "different-bucket"
        self.assert_ignored()

    def test_ignores_other_account(self):
        self.event["account"] = "444455556666"
        self.assert_ignored()

    def test_ignores_other_region(self):
        self.event["region"] = "us-west-2"
        self.assert_ignored()

    def test_ignores_failed_creation(self):
        self.event["detail"]["errorCode"] = "AccessDenied"
        self.assert_ignored()

    def test_ignores_its_own_versioning_api_call(self):
        self.event["detail"]["eventName"] = "PutBucketVersioning"
        self.assert_ignored()

    def test_ignores_malformed_event(self):
        self.event["detail"]["requestParameters"] = None
        self.assert_ignored()

    def test_write_failure_surfaces_for_lambda_retry(self):
        self.s3.get_bucket_versioning.return_value = {}
        self.s3.put_bucket_versioning.side_effect = RuntimeError("write failed")

        with self.assertRaisesRegex(RuntimeError, "write failed"):
            lambda_handler(self.event, None)
        self.assertEqual(self.logs.getvalue(), "")

    def assert_ignored(self):
        self.assertEqual(lambda_handler(self.event, None), {"action": "ignored"})
        self.client.assert_not_called()


if __name__ == "__main__":
    unittest.main()
