# 📊 Data Analysis Protocol for Microfluidic Experiments

This repository provides Fiji (ImageJ) macros and MATLAB scripts that analyze pressure and flow sensor data and microscopy images (brightfield, GFP, FRET) from microfluidic biofilm experiments.

---

## Repository layout

```
analysis_scripts/
├── 01_preprocessing/           # image renaming, alignment, registration, thresholding, illumination fixes
│   ├── shading_correction/     # flat-field correction of mosaic tiles (self-contained, own README)
│   └── merge_mosaic/           # Fiji macros that stack channels and stitch tiles (own README)
├── 02_image_analysis/          # background subtraction, biomass occupation, density overlay, growth/erosion, biomass age
├── 03_oxygen_optodes/          # FRET/GFP ratio, DO heatmaps, O2 consumption rate fit
│   └── optode_calibration/     # optode calibration macro, fit, and ROI (own README)
├── 04_hydraulics/              # sensor cleaning, pseudo-steady state, hydraulics at image times
│   └── bulk_permeability/      # bulk permeability across experiments (own README)
├── 05_transport_simulations/   # postprocessing of pore-scale simulations
│   ├── velocity_shear_fields/  # velocity, shear stress, pressure, and flux maps and PDFs
│   └── transport_postprocess/  # BTC/RTD, ADE fits, dispersivity, biofilm permeability (own README)
├── figures/                    # manuscript and diagnostic figures
├── functions/                  # helper functions called by the scripts
├── templates/                  # folder setup script, Excel log templates, reference grain masks
└── docs/                       # supporting documents (optode calibration derivations)
```

### How the scripts find your data

Clone this repository **into the root folder of each experiment**. The scripts in `01_` to `04_` and in `figures/` locate the experiment folder from their own location (two levels up), so they read and write the experiment folders below no matter which folder MATLAB is in when you press **Run**.

> *Note:* If you run a script one section at a time (**Run Section** / Ctrl+Enter), first `cd` into that script's folder. MATLAB does not report a script's location in that mode, so the script falls back to the current folder.

The scripts in `05_transport_simulations/`, `04_hydraulics/bulk_permeability/`, and `figures/plot_1panel_for_all_replicates.m` work across several experiments. They read the data folders set at the top of each script (edit those paths before running).

### Requirements

- MATLAB with the Image Processing Toolbox and the Optimization Toolbox
- Fiji (ImageJ) with the *Linear Stack Alignment with SIFT* plugin and Bio-Formats
- Windows paths: the scripts build paths with `\`, and `create_project_folders.bat` is a Windows batch file

---

### **Grain Mask Images**
- Reference grain masks are in [`templates/grain_mask/`](templates/grain_mask). `01_preprocessing/registration.m` asks you to pick one the first time it runs.

## **Preparation/Pre-processing**

### **Folder Structure Setup**
- Clone the **`analysis_scripts`** repository from GitHub into the **main root** of the experiment folder.
- Run `templates/create_project_folders.bat` to generate all required folders and subfolders as below.
- Rename `Leica images` in the folder into **`original_images_readings`**, then move the `ElveFlow data` folder into it.
- Save all documentation files like `test_report`s or `culture verification` images in the `docs/` folder of the experiment.

```
MainFolderProject/
├── raw_data/                 # Original, untouched raw data (images, sensor data)
│   ├── images/
│   │   ├── bf_red_channel/
│   │   └── gfp_channel/
│   └── sensor_readings/
│
├── processed_data/           # Final, polished outputs of processing
│   ├── do_ratio/                     # Optode DO ratio images (struct data, pixelwise)
│   ├── do_mapped/                    # Optode DO ratio images (struct data, blockwise, same size as heatmap images)
│   ├── do_heatmap/
│   ├── biomass_occupation_bulkDO/    # Biomass occupation and bulk DO time series (struct data)
│   ├── growth_erosion_timepoints/    # Biomass growth and erosion data (struct data)
│   ├── biomass_age/                  # Biomass age stacks
│   ├── plots/                        # Figures (fig, png, pdf, tif)
│   │   └── replicate_data/           # Per-experiment data for the replicate overlay figure
│   └── pq_cleaned_data/              # CSV files of clean flowrate and ΔP data (including smoothed data)
│
├── processed_images/         # Image-based outputs (masks, registered, thresholded)
│   ├── grain_mask/                  # Resized and inverted grain mask of this experiment
│   ├── registered_images/           # All registered images (all channels)
│   ├── heatmap_images/              # DO heatmap images (blockwise, same size as do_mapped data)
│   ├── background_subtracted/       # Background-subtracted images (ready for thresholding)
│   ├── biomass_density_overlay/     # Biomass density overlay images
│   ├── thresholded_images/          # Thresholded images
│   │   └── sensitivity_0.##_main_results/   # One folder per thresholding sensitivity
│   └── growth_erosion_images/       # Biomass growth and erosion images
│       ├── growth/
│       ├── erosion/
│       └── net_visual/
│
├── analysis_scripts/         # This repository
│
├── original_images_readings/ # Original Leica and Elveflow exports
│
├── logs/                     # Log files (transform matrices, imaging timestamps, sensor offsets, alignment)
│
└── docs/                     # Experiment documentation (test reports, notes)
```

### **Copy Sensor Data**
- Place the pressure and flow sensor **`.txt`** files in:
  ```
  raw_data/sensor_readings/
  ```
- Use the following filename formats:
  - *Constant pressure experiments:* `__ob1_pressures.txt`, `__reader_flowrate.txt`
  - *Constant flow rate experiments:* `__ob1_flowrate.txt`, `__reader_pressures.txt`

### **Copy Experimental Images**
- Export all **RAW IMAGE** of channels (Brightfield, FRET) from **LAS X software** into:
  ```
  raw_data/images/bf_red_channel/
  ```
  as `.tif` files (make sure you choose RAW).
- Export **RAW IMAGE** of GFP channel from **LAS X software** into: ([see google doc for details](https://docs.google.com/document/d/1rX5TPAGcIr966Zn2Bn92IoGF9PZxMy9OTDXNga8oEyc/edit?usp=sharing))
  ```
  raw_data/images/gfp_channel/
  ```
  as `.tif` files (make sure you choose RAW).
- File naming convention (done automatically by LAS X):
  - `..._ch00.tif` → Brightfield
  - `..._ch01.tif` → FRET
> *Note:* If images are captured manually with timestamp-based filenames (e.g. 202607211658.tif), run `01_preprocessing/rename_tif_sequence.m` to rename them into the sequential format `stitched_tXX_ch00.tif`.

> *Note:* If you only need specific images (specific times) from an image series, use the **crop** tool in LAS X. Set the start and end slice to create a new series from the original one.

> *Note:* Tiled mosaics can be flat-field corrected with `01_preprocessing/shading_correction/` and stacked and stitched with `01_preprocessing/merge_mosaic/`. See the README in each folder.

### **Brightfield Intensity Correction (developed for Leica DMi1)**
- Rescales brightfield images captured at a different light intensity so they match a correctly lit reference image. The grain mask serves as the calibration reference.
- Open the script in MATLAB and define the inputs at the top:
  ```
  01_preprocessing/light_adjustment.m
  ```
> *Note:* The mask and the fitting images must be registered and aligned.

### **Create Imaging Timestamp Log**
- Using `Properties` in **LAS X software**, create an Excel file in the `logs/` folder named:
  ```
  imaging_timestamp.xlsx
  ```
  > *Note:* Use [this template](templates/imaging_timestamp.xlsx) for reference.
- Include the following columns:
  - `Image#`
  - `Datetime`
- The first row should be:
  ```
  Image# = 0
  ```
  marking the beginning of the experiment.
- The second row format should be:
  ```
  mm/dd/yyyy hh:mm:ss AM/PM
  ```

### **Create Sensors Offset Log**
- Using the `Offset` section in **`docs/test_report.pdf`**, create an Excel file in the `logs/` folder named:
  ```
  sensor_offset.xlsx
  ```
- Include the following columns:
  - `flowrate`
  - `pressure_diff`
> *Note:* Use [this template](templates/sensor_offset.xlsx) for reference.

### **Define the Reactor Section**
- `templates/create_project_folders.bat` copies [`reactor_crop.xlsx`](templates/reactor_crop.xlsx) into `logs/`. If it is missing, copy it there yourself.
- It sets the part of the reactor that `02_image_analysis/biomass_occupation_bulkDO_cal.m` uses for biomass occupation and bulk DO:
  - `x_left_px`, `x_right_px`: left and right edges, in pixels of the reference grain mask (default 105 and 6605)
  - `reference_width_px`: width of that mask (`mask_long_hip.tif`: 6710 x 4332 px, so 6710)
- The script scales the edges to the width of each image, so the same values work for the thresholded images and the blockwise DO maps. Narrow the range to analyse only part of the reactor.
> *Note:* Without `logs/reactor_crop.xlsx`, the script uses the defaults and prints a warning. The crop used is saved in the results as `data.reactor_crop`.

### **Optode Calibration (if any)**
> *Note:* The full procedure is in [`03_oxygen_optodes/optode_calibration/README.md`](03_oxygen_optodes/optode_calibration/README.md).
- Copy the folder **`03_oxygen_optodes/optode_calibration`** into the main calibration images folder.
- Open Fiji ImageJ, then using `Analyze > Tools > ROI Manager`, open `calibrationROI.roi`.
- Open the calibration images LIF file in Fiji and select `Hyperstack` as the view, then `Select All` and `OK`.
- Go to `Image > Stacks > Tools > Concatenate`, check `All open windows` and `Open as 4D image`, and press `OK`.
- Open `extract_calib_data.ijm` and click Run.
- In the `Results` window, using `File > Save`, save the data as `opt##_id##.csv`, where the name gives the optode batch# and the calibration replicate id#.
- Open the CSV file, then enter the DO value of each image in column F with the label `O2`.
- Open and run this MATLAB script in the same folder:
  ```
  calib_joint_fit.m
  ```
  It writes `calibration_summary_opt##.csv`. Move this file into the `logs/` folder of the experiment.

---

## **Process Images**

### **Cleaning & smoothing flowrate and pressure data**
- Open and run in MATLAB:
  ```
  04_hydraulics/pq_cleaning.m
  ```
> *Note:* The default smoothing window is 20 s, but it can be changed.

### **Generating Transform Matrices for Image Alignment**
- Open and run this Fiji ImageJ macro:
  ```
  01_preprocessing/transform_bf.ijm
  ```
- Enter `ch00` as the channel ID for brightfield.
> *Note:* Before closing the Aligned_BF stack, check that Fiji aligned the images correctly.
- When the macro finishes, the log is saved in:
  ```
  logs/transform_matrices.txt
  ```

### **Registration and Thresholding**
- Open this script in MATLAB:
  ```
  01_preprocessing/registration.m
  ```
- Set the **biofilm thresholding sensitivity** (default 0.5), then run the script.
- For manual alignment, select four corresponding points, located at the four corners, in both images.
> *Note:* To proceed after making a selection, close the window.
- After the mask is applied, **compare the alignment**. If it looks good, choose **'Yes'**.
> *Note:* All alignment information is saved in `logs/manual_alignment.mat` for the next run.
- All aligned BF and FRET images are saved in:
  ```
  processed_images/registered_images/
  ```
- All thresholded images are saved in:
  ```
  processed_images/thresholded_images/sensitivity_0.##_main_results/
  ```

### **DO Ratio and Distribution Heatmap (if any)**
- Open and run in MATLAB:
  ```
  03_oxygen_optodes/ratio_cal.m
  ```
- All DO ratio data (pixelwise, the same size as the raw FRET images) are saved in:
  ```
  processed_data/do_ratio/
  ```
> *Note:* The struct data in `do_ratio` feed the blockwise (block-averaged) heatmaps in the next step.
- Open and run in MATLAB:
  ```
  03_oxygen_optodes/heatmap_cal.m
  ```
- All DO heatmap images and data (blockwise) are saved in:
  ```
  processed_data/do_mapped/
  processed_images/heatmap_images/
  ```
- To estimate the O2 consumption rate of the biomass from the DO map of a no-flow interval, set the inputs at the top of and run:
  ```
  03_oxygen_optodes/estimate_reaction_rate_profile.m
  ```

---

## **Post-Processing Images**

### **Biomass Occupation and Bulk DO Calculations**
- Open and run in MATLAB:
  ```
  02_image_analysis/biomass_occupation_bulkDO_cal.m
  ```
- The reactor section comes from `logs/reactor_crop.xlsx` (see **Define the Reactor Section**).
- Biomass occupation and bulk DO data are saved in:
  ```
  processed_data/biomass_occupation_bulkDO/
  ```

### **Pseudo-Steady State Assessment**
- Open and run in MATLAB (set the analysis window at the top of the script):
  ```
  04_hydraulics/PSS_assessment.m
  ```

### **Hydraulic Data at Selected Images**
- Reports ΔP and flowrate at the images you choose, printed as a table in the MATLAB Command Window.
- Requires the outputs of `pq_cleaning.m` and the imaging timestamp log:
  ```
  processed_data/pq_cleaned_data/cleaned_flowrate.csv
  processed_data/pq_cleaned_data/cleaned_pressures.csv
  logs/imaging_timestamp.xlsx
  ```
- Open and run in MATLAB:
  ```
  04_hydraulics/hydraulics_at_images.m
  ```
- Enter the image numbers when asked, e.g. `[0 10 25 40]`. Image `#00` is the first row of `imaging_timestamp.xlsx`.
- For each image, the script finds the sensor sample closest to the image time and averages **15 samples before and 15 samples after** it (31 samples, about ±15 s at 1 Hz). It reports mean ± std for ΔP (mbar) and flowrate (µL/min), the image timestamp, the experiment time (h, from the earliest timestamp), and the number of samples used:
  ```
  Image   Timestamp              Time (h)   ΔP (mbar)              Flowrate (µL/min)         n
  #10     2026-10-17 08:02:11       10.83      0.412 ± 0.158          1.791 ± 0.012          31
  ```
- Settings at the top of the script:
  - `IMAGE_NUMBERS`: set e.g. `[0 10 25]` to skip the prompt; leave `[]` to be asked.
  - `N_AVG`: number of samples averaged before and after each image (default 15).
  - `MAX_GAP_S`: warns if the closest sensor sample is farther than this from the image (default 5 s).
> *Note:* The script averages the unsmoothed `q` and `dP` columns (offsets already removed by `pq_cleaning.m`), so the ±15-sample window is the only smoothing applied.

> *Note:* A ⚠ line under a row means the image falls in a sensor logging gap or near the start or end of the log, so fewer samples were averaged. The script also warns if `imaging_timestamp.xlsx` is out of order; fix the timestamps before using the values.

> *Note:* At low flowrates, ΔP is close to the sensor noise (~0.17 mbar), so report the ± value with the mean.

### **Bulk Permeability Across Experiments**
- See [`04_hydraulics/bulk_permeability/readme.md`](04_hydraulics/bulk_permeability/readme.md).

### **Biomass Density Overlay (not up to date code)**
- Open and run in MATLAB:
  ```
  02_image_analysis/bioOccu_density_overlay.m
  ```
- Biomass density overlay images are saved in:
  ```
  processed_images/biomass_density_overlay/
  ```

### **%Growth and %Erosion Calculation (not up to date code)**
- Open and run in MATLAB:
  ```
  02_image_analysis/growth_erosion_cal.m
  ```
- The MAT file with %Growth and %Erosion is saved in:
  ```
  processed_data/growth_erosion_timepoints/
  ```
- All growth and erosion images are saved in:
  ```
  processed_images/growth_erosion_images/
  ```

### **Biomass Age Calculation (not up to date code)**
- Open and run in MATLAB:
  ```
  02_image_analysis/biomass_age_cal.m
  ```
- The MAT files are saved in:
  ```
  processed_data/biomass_age/
  ```
- For the ridgeline and density figures, see **Biomass Age Plot** below.

---

## **Transport and Simulation Postprocessing**

- `05_transport_simulations/velocity_shear_fields/` maps and pools velocity, shear stress, pressure, and flux fields from the pore-scale simulations, and fits flux-weighted ADE models to breakthrough curves.
- `05_transport_simulations/transport_postprocess/` computes BTC/RTD, ADE dispersion fits, velocity variance and dispersivity, and biofilm permeability. See its [readme](05_transport_simulations/transport_postprocess/readme.md).
> *Note:* These scripts read the simulation data folders set at the top of each script. Update those paths to your own data location before running.

---

## **Data Plotting**

All figures are saved in `processed_data/plots/` of the experiment.

| Script | Figure |
|---|---|
| `figures/plot_1panel_for_manuscripts_v2.m` | Single-panel time series for the manuscript: hydraulics, total biomass, bulk DO; t = 0 at peak permeability. Also saves data for the replicate overlay. |
| `figures/plot_1panel_for_manuscripts.m` | Earlier version of the single-panel time series (DO rescaled to %) |
| `figures/plot_1panel_for_all_replicates.m` | Overlay of several experiments or replicates (edit the experiment folder list at the top) |
| `figures/plot_2panels_w_image_numbers.m` | Two-panel figure: biomass and DO (top), flowrate and ΔP (bottom) |
| `figures/plot_1panel_only_hydraulics.m` | Flowrate and ΔP only, read directly from the raw sensor files |
| `figures/plot_density_evolution.m` | Space-time heatmap of biofilm density from the thresholded biomass matrices |
| `figures/plot_biomass_age.m` | Ridgeline and density plots of biomass age (not up to date code) |

---

## **Old scripts/macros**
### **Background Subtraction in Fiji (optional)**
- `02_image_analysis/BackSub_Thresholding.ijm` subtracts the t = 0 brightfield image from each registered image, removes grains with the inverted grain mask, and thresholds with Otsu.
> *Note:* This macro saves its outputs to `Desktop\background_subtracted\` and `Desktop\thresholded_images\`. Move them into `processed_images/` before running `bioOccu_density_overlay.m`.

---
