import os
import pathlib
import shutil
import subprocess
import tempfile
import unittest

import yaml


ROOT = pathlib.Path(__file__).resolve().parents[1]
APP = ROOT / "examples/app-repository"


class AppRepositoryTemplateTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.objects = {}
        for path in (APP / "deploy").glob("*.yaml"):
            if path.name == "kustomization.yaml":
                continue
            with path.open(encoding="utf-8") as stream:
                cls.objects.update(
                    {item["kind"]: item for item in yaml.safe_load_all(stream) if item}
                )

    def test_container_is_pinned_and_hardened(self):
        deployment = self.objects["Deployment"]
        pod = deployment["spec"]["template"]["spec"]
        container = pod["containers"][0]
        self.assertTrue(container["image"].startswith("ghcr.io/replace-this/"))
        self.assertFalse(pod["automountServiceAccountToken"])
        self.assertTrue(container["securityContext"]["runAsNonRoot"])
        self.assertTrue(container["securityContext"]["readOnlyRootFilesystem"])
        self.assertIn("startupProbe", container)
        self.assertIn("readinessProbe", container)
        self.assertIn("livenessProbe", container)
        self.assertTrue(container["resources"]["requests"])
        self.assertTrue(container["resources"]["limits"])

    def test_ingress_uses_internal_service_and_disruption_budget(self):
        service = self.objects["Service"]
        ingress = self.objects["Ingress"]
        budget = self.objects["PodDisruptionBudget"]
        self.assertEqual(service["spec"]["type"], "ClusterIP")
        self.assertEqual(ingress["spec"]["ingressClassName"], "traefik")
        self.assertEqual(
            ingress["spec"]["rules"][0]["http"]["paths"][0]["backend"]["service"]["name"],
            service["metadata"]["name"],
        )
        self.assertEqual(budget["spec"]["minAvailable"], 1)

    def test_dockerfile_uses_a_digest_pinned_base(self):
        dockerfile = (APP / "Dockerfile").read_text(encoding="utf-8")
        self.assertRegex(dockerfile, r"(?m)^FROM \S+@sha256:[a-f0-9]{64}$")

    def test_published_image_supports_both_cluster_architectures(self):
        workflow = (APP / ".github/workflows/publish.yml").read_text(encoding="utf-8")
        self.assertIn("docker/setup-qemu-action@v4", workflow)
        self.assertIn("platforms: linux/amd64,linux/arm64", workflow)

    def test_deploy_script_rejects_non_digest_images(self):
        result = subprocess.run(
            [
                str(APP / "scripts/deploy.sh"),
                "--infra-checkout",
                "/tmp",
                "--repository",
                "owner/repository",
                "--app",
                "example-web",
                "--image",
                "ghcr.io/owner/app:commit",
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("release tag and sha256 digest", result.stderr)

    @unittest.skipUnless(shutil.which("kustomize"), "Kustomize is required")
    def test_deploy_script_opens_gitops_pr_with_immutable_image(self):
        with tempfile.TemporaryDirectory(prefix="cluster-app-deploy-") as temporary:
            temp = pathlib.Path(temporary)
            remote = temp / "remote.git"
            seed = temp / "seed"
            checkout = temp / "checkout"
            fake_bin = temp / "bin"
            fake_bin.mkdir()
            git_config = temp / "gitconfig"
            github_log = temp / "gh.log"
            repository_url = "https://github.com/owner/cluster.git"
            env = os.environ.copy()
            env["GIT_CONFIG_GLOBAL"] = str(git_config)
            env["PATH"] = f"{fake_bin}{os.pathsep}{env['PATH']}"
            env["GH_LOG"] = str(github_log)

            subprocess.run(
                [
                    "git",
                    "config",
                    "--file",
                    str(git_config),
                    f"url.file://{remote}.insteadOf",
                    repository_url,
                ],
                check=True,
            )
            subprocess.run(
                ["git", "init", "--bare", "--initial-branch=main", str(remote)],
                check=True,
                capture_output=True,
                text=True,
            )
            seed.mkdir()
            subprocess.run(
                ["git", "init", "--initial-branch=main", str(seed)],
                check=True,
                capture_output=True,
                text=True,
            )
            subprocess.run(["git", "-C", str(seed), "config", "user.name", "Test"], check=True)
            subprocess.run(
                ["git", "-C", str(seed), "config", "user.email", "test@example.invalid"],
                check=True,
            )
            apps = seed / "apps"
            apps.mkdir()
            (apps / "kustomization.yaml").write_text(
                "apiVersion: kustomize.config.k8s.io/v1beta1\n"
                "kind: Kustomization\n"
                "resources:\n",
                encoding="utf-8",
            )
            subprocess.run(["git", "-C", str(seed), "add", "apps"], check=True)
            subprocess.run(
                ["git", "-C", str(seed), "commit", "-m", "Initial infrastructure"],
                check=True,
                capture_output=True,
                text=True,
            )
            subprocess.run(
                ["git", "-C", str(seed), "remote", "add", "origin", repository_url],
                check=True,
            )
            subprocess.run(
                ["git", "-C", str(seed), "push", "-u", "origin", "main"],
                check=True,
                capture_output=True,
                text=True,
                env=env,
            )
            subprocess.run(
                ["git", "clone", repository_url, str(checkout)],
                check=True,
                capture_output=True,
                text=True,
                env=env,
            )
            subprocess.run(
                ["git", "-C", str(checkout), "remote", "set-url", "origin", repository_url],
                check=True,
            )
            git_cli = fake_bin / "git"
            git_cli.write_text(
                "#!/usr/bin/env bash\n"
                "if [[ $# -eq 5 && $1 == -C && $2 == \"$INFRA_CHECKOUT\""
                " && $3 == remote && $4 == get-url && $5 == origin ]]; then\n"
                "  printf '%s\\n' \"$INFRA_ORIGIN\"\n"
                "else\n"
                "  exec \"$REAL_GIT\" \"$@\"\n"
                "fi\n",
                encoding="utf-8",
            )
            git_cli.chmod(0o755)
            env["REAL_GIT"] = shutil.which("git") or "git"
            env["INFRA_CHECKOUT"] = str(checkout)
            env["INFRA_ORIGIN"] = repository_url
            github_cli = fake_bin / "gh"
            github_cli.write_text(
                "#!/usr/bin/env bash\nprintf '%s\\n' \"$*\" >> \"$GH_LOG\"\n",
                encoding="utf-8",
            )
            github_cli.chmod(0o755)

            image = f"ghcr.io/owner/web:{'a' * 40}@sha256:{'b' * 64}"
            deployment = subprocess.run(
                [
                    str(APP / "scripts/deploy.sh"),
                    "--infra-checkout",
                    str(checkout),
                    "--repository",
                    "owner/cluster",
                    "--app",
                    "example-web",
                    "--image",
                    image,
                ],
                check=False,
                capture_output=True,
                text=True,
                env=env,
            )
            self.assertEqual(deployment.returncode, 0, deployment.stderr)

            branches = subprocess.check_output(
                [
                    "git",
                    "--git-dir",
                    str(remote),
                    "for-each-ref",
                    "--format=%(refname:short)",
                    "refs/heads/deploy/",
                ],
                text=True,
            ).splitlines()
            self.assertEqual(len(branches), 1)
            manifest = subprocess.check_output(
                [
                    "git",
                    "--git-dir",
                    str(remote),
                    "show",
                    f"{branches[0]}:apps/example-web/deployment.yaml",
                ],
                text=True,
            )
            self.assertIn(f"image: {image}", manifest)
            root_kustomization = subprocess.check_output(
                [
                    "git",
                    "--git-dir",
                    str(remote),
                    "show",
                    f"{branches[0]}:apps/kustomization.yaml",
                ],
                text=True,
            )
            self.assertIn("  - example-web\n", root_kustomization)
            self.assertIn("pr create", github_log.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
