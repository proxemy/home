{
  config,
  pkgs,
  secrets,
  ...
}:
{
  nixpkgs.config.allowUnfreePackages = [
    "nvidia-kernel-modules"
    "nvidia-settings"
    "nvidia-x11"

    "cuda-merged"
    "libcublas"
    "libcufft"
    "libcurand"
    "libcusolver"
    "libcusparse"
    "libnpp"
    "libnvjitlink"
    "libnvvm"
    "cccl"
    #"cuda_cccl"
    "cuda_cudart"
    #"cuda_cuobjdump"
    #"cuda_cupti"
    #"cuda_cuxxfilt"
    "cuda_crt"
    #"cuda_gdb"
    "cuda_nvcc"
    #"cuda_nvdisasm"
    "cuda_nvml_dev"
    #"cuda_nvprune"
    "cuda_nvrtc"
    #"cuda_nvtx"
    #"cuda_profiler_api"
    #"cuda_sanitizer_api"
  ];

  services.xserver.videoDrivers = [ "nvidia" ];

  hardware = {
    enableRedistributableFirmware = true;

    nvidia = {
      #enabled = true; # implicitly enabled, cant be set multiple times
      open = false;
      nvidiaSettings = true;
      package = config.boot.kernelPackages.nvidiaPackages.latest;

      gsp.enable = true;
      videoAcceleration = true;
      forceFullCompositionPipeline = true;
      dynamicBoost.enable = true;
      powerManagement.enable = true;
    };
  };

  users.users.${secrets.username}.packages = [ pkgs.nvtop ];
}
