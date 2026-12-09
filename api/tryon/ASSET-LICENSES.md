# Try-on models and assets

| Asset | What it is | Licence | Used |
| --- | --- | --- | --- |
| Anny body model | Parametric body (NAVER Labs) | Apache-2.0 code, CC0 assets | yes: reference and shopper bodies |
| GarmentCode | Parametric sewing patterns (ETH Zurich) | MIT | yes: pattern and box mesh |
| NVIDIA Warp | GPU cloth simulation | Apache-2.0 | yes: drape |
| MediaPipe Pose Landmarker | Pose landmarks used to align a photo to the mesh | Apache-2.0 | yes: texture projection |
| FASHN `tryon-v1.6` (hosted API) | Diffusion virtual try-on: shopper photo plus garment photo to a photo of the shopper wearing it | Commercial use licence with the on-demand API plan (https://fashn.ai/pricing); API credits $0.075 each, 1 credit per output image | yes: the default photo-realistic Try On provider (R59), behind `tryon.render.Provider` |
| Google Vertex AI `virtual-try-on-001` (hosted API) | Same job, second provider | Google Cloud terms; per-image price not stated on the model page, confirm on the Vertex pricing page before enabling | seam only, `tryon.render.VertexProvider` |
| `assets/base-clothing/{female,male}.jpg` | Flat-lay pictures of plain fitted grey base clothing, the garment the Measure portrait (R60) dresses the customer in | Generated for Apparule with Higgsfield (nano banana 2); project-owned, no real person or brand | yes: Measure portrait |
| CatVTON | Open diffusion try-on, under 8 GB VRAM at 1024x768 | CC BY-NC-SA 4.0 code and weights (https://huggingface.co/zhengchong/CatVTON): not for commercial use | rejected |
| IDM-VTON | Open diffusion try-on | CC BY-NC-SA 4.0 code and weights (https://huggingface.co/yisol/IDM-VTON): not for commercial use | rejected |
| OOTDiffusion | Open diffusion try-on | CC BY-NC-SA 4.0 weights (https://huggingface.co/levihsu/OOTDiffusion): not for commercial use | rejected |

Why a hosted API: every open try-on model above is non-commercial, and CatVTON, the lightest, needs under 8 GB of VRAM against homebox's 4 GB MX250. The photographs leave Apparule's storage only for the render call; the provider's terms on retention must be checked before launch.
