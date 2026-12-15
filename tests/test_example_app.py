import pathlib
import unittest

import yaml


ROOT = pathlib.Path(__file__).resolve().parents[1]


class ExampleApplicationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with (ROOT / "apps/whoami/app.yaml").open(encoding="utf-8") as stream:
            cls.objects = {item["kind"]: item for item in yaml.safe_load_all(stream)}

    def test_replica_and_disruption_budget(self):
        deployment = self.objects["Deployment"]["spec"]
        budget = self.objects["PodDisruptionBudget"]["spec"]
        self.assertGreaterEqual(deployment["replicas"], 2)
        self.assertEqual(budget["minAvailable"], 1)
        self.assertEqual(deployment["selector"]["matchLabels"], budget["selector"]["matchLabels"])

    def test_service_routes_to_nonprivileged_port(self):
        pod = self.objects["Deployment"]["spec"]["template"]["spec"]
        container = pod["containers"][0]
        self.assertFalse(pod["automountServiceAccountToken"])
        self.assertTrue(container["securityContext"]["runAsNonRoot"])
        self.assertEqual(container["ports"][0]["containerPort"], 8080)
        self.assertEqual(self.objects["Service"]["spec"]["ports"][0]["targetPort"], "http")
        self.assertIn("readinessProbe", container)


if __name__ == "__main__":
    unittest.main()
