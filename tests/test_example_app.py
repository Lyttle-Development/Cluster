import pathlib
import unittest

import yaml


ROOT = pathlib.Path(__file__).resolve().parents[1]


class ExampleApplicationTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.objects = {}
        for path in (ROOT / "apps/whoami").glob("*.yaml"):
            if path.name == "kustomization.yaml":
                continue
            with path.open(encoding="utf-8") as stream:
                cls.objects.update(
                    {item["kind"]: item for item in yaml.safe_load_all(stream) if item}
                )

    def test_replica_and_disruption_budget(self):
        deployment = self.objects["Deployment"]["spec"]
        budget = self.objects["PodDisruptionBudget"]["spec"]
        self.assertGreaterEqual(deployment["replicas"], 2)
        self.assertEqual(budget["minAvailable"], 1)
        self.assertEqual(deployment["selector"]["matchLabels"], budget["selector"]["matchLabels"])
        self.assertEqual(
            deployment["template"]["spec"]["topologySpreadConstraints"][0]["whenUnsatisfiable"],
            "ScheduleAnyway",
        )

    def test_service_routes_to_nonprivileged_port(self):
        pod = self.objects["Deployment"]["spec"]["template"]["spec"]
        container = pod["containers"][0]
        self.assertFalse(pod["automountServiceAccountToken"])
        self.assertTrue(container["securityContext"]["runAsNonRoot"])
        self.assertEqual(container["ports"][0]["containerPort"], 8080)
        self.assertEqual(self.objects["Service"]["spec"]["ports"][0]["targetPort"], "http")
        self.assertIn("readinessProbe", container)
        self.assertEqual(container["securityContext"]["readOnlyRootFilesystem"], True)


if __name__ == "__main__":
    unittest.main()
