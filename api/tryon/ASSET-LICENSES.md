# Try-on models and assets

| Asset | What it is | Licence | Used |
| --- | --- | --- | --- |
| Anny body model | Parametric body (NAVER Labs) | Apache-2.0 code, CC0 assets | yes: reference and shopper bodies |
| GarmentCode | Parametric sewing patterns (ETH Zurich), cloned at a pinned commit into the image | MIT | yes: pattern and box mesh |
| NVIDIA Warp, GarmentCode fork (`NvidiaWarp-GarmentCode`, from Warp 1.0.0-beta.6) | GPU cloth simulation GarmentCode's drape needs (self-collision, attachment and body-collision kernels upstream Warp lacks) | NVIDIA Source Code License for Warp: use limited to research or evaluation purposes (section 3.3); redistribution only under the same licence | development only. The cloud image builds it in only with `WITH_WARP=true`, which stays off until the licence is settled with NVIDIA |
| NVIDIA Warp, upstream 1.x | Same engine without the GarmentCode kernels | Apache-2.0 | no: cannot run GarmentCode's simulation |
| PyTorch (CPU) | Runs the Anny body model | BSD-3-Clause | yes: body portraits and fits |
| NVIDIA CUDA runtime (`nvidia/cuda` base image) | Runtime libraries of the GPU drape job | NVIDIA CUDA EULA, which allows redistribution of the runtime in a container | yes: the image base |
| `assets/g3d/bodies` (reference bodies `f_avg`, `m_avg`) | Anny bodies in GarmentCode's frame with their tailor measures and the vertex groups of `ggg_body_segmentation.json`, the bodies the cloth is draped on | Derived from the Anny assets (CC0) and GarmentCode (MIT); project-owned | yes: drape job |
| MediaPipe Pose Landmarker | Pose landmarks used to align a photo to the mesh | Apache-2.0 | yes: texture projection |
| FASHN `tryon-v1.6` (hosted API) | Diffusion virtual try-on: shopper photo plus garment photo to a photo of the shopper wearing it | Commercial use licence with the on-demand API plan (https://fashn.ai/pricing); API credits $0.075 each, 1 credit per output image | yes: the default photo-realistic Try On provider (R59), behind `tryon.render.Provider` |
| Google Vertex AI `virtual-try-on-001` (hosted API) | Same job, second provider | Google Cloud terms; per-image price not stated on the model page, confirm on the Vertex pricing page before enabling | seam only, `tryon.render.VertexProvider` |
| `assets/base-clothing/{female,male}.jpg` | Flat-lay pictures of plain fitted grey base clothing, the garment the Measure portrait (R60) dresses the customer in | Generated for Apparule with Higgsfield (nano banana 2); project-owned, no real person or brand | yes: Measure portrait |
| CatVTON | Open diffusion try-on, under 8 GB VRAM at 1024x768 | CC BY-NC-SA 4.0 code and weights (https://huggingface.co/zhengchong/CatVTON): not for commercial use | rejected |
| IDM-VTON | Open diffusion try-on | CC BY-NC-SA 4.0 code and weights (https://huggingface.co/yisol/IDM-VTON): not for commercial use | rejected |
| OOTDiffusion | Open diffusion try-on | CC BY-NC-SA 4.0 weights (https://huggingface.co/levihsu/OOTDiffusion): not for commercial use | rejected |

Why a hosted API: every open try-on model above is non-commercial, and CatVTON, the lightest, needs under 8 GB of VRAM against homebox's 4 GB MX250. The photographs leave Apparule's storage only for the render call; the provider's terms on retention must be checked before launch.
