# Singularity UPSTREAM cloud kernel build

Free GitHub Actions build of [The-Anomalist/Singularity-UPSTREAM](https://github.com/The-Anomalist/Singularity-UPSTREAM) (`plasma` branch).

The workflow:

1. Frees disk space and adds swap on the GitHub-hosted Ubuntu runner.
2. Downloads the exact toolchain used by the upstream release: AOSP Clang r596125 (Android Clang 22.0.2).
3. Clones the upstream kernel with its `KernelSU-Next` submodule.
4. Builds `vendor/kona-perf_defconfig` with `ARCH=arm64 LLVM=1` and produces:
   - `Image-KSU` (KernelSU + SUSFS enabled, upstream defconfig)
   - `Image-NoKSU` (same tree/config with `CONFIG_KSU` disabled)
   - `dtb.img` (unified kona v2.1 / v2 / v1 FDT bundle)
   - `dtbo.img` (4 OnePlus overlays, AVB footer added with algorithm NONE, padded to 24 MiB)
   - `Singularity-Unified-<kernelrelease>.zip` AnyKernel3 flashable package using the latest upstream `1.5.8` installer assets
5. Uploads `dist/` as the `singularity-unified-build` Actions artifact.

## Run

```sh
gh workflow run build.yml --repo gingerboy92/singularity-upstream-build
gh run watch --repo gingerboy92/singularity-upstream-build
gh run download --repo gingerboy92/singularity-upstream-build -n singularity-unified-build -D download
```
