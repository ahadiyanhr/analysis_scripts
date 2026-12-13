@echo off
setlocal

:: Get the full path of the directory where this batch file is located (e.g., C:\Projects\MyExperimentProject\analysis_scripts\templates\)
:: This file sits in analysis_scripts\templates\, so the experiment folder is TWO levels up.
set "CURRENT_SCRIPT_LOCATION=%~dp0"
set "TEMPLATES_PATH=%~dp0"

echo.
echo Running script from: "%CURRENT_SCRIPT_LOCATION%"

:: Navigate to the parent directory of analysis_scripts (two levels above templates\).
:: This parent directory will now be considered the main project folder.
pushd "%CURRENT_SCRIPT_LOCATION%"
cd ..\..
set "MAIN_PROJECT_PATH=%CD%"
popd

echo Setting the main project path to: "%MAIN_PROJECT_PATH%"

:: Change directory to the main project path (the parent of analysis_scripts)
cd /d "%MAIN_PROJECT_PATH%"

:: --- Create Raw Data Folders ---
echo.
echo Creating Raw Data folders...
mkdir "raw_data"
mkdir "raw_data\images"
mkdir "raw_data\images\bf_red_channel"
mkdir "raw_data\images\gfp_channel"
mkdir "raw_data\sensor_readings"

:: --- Create Processed Data Folder ---
echo.
echo Creating Processed Data folder...
mkdir "processed_data"
mkdir "processed_data\do_ratio"
mkdir "processed_data\do_mapped"
mkdir "processed_data\do_heatmap"
mkdir "processed_data\biomass_occupation_bulkDO"
mkdir "processed_data\plots"
mkdir "processed_data\plots\replicate_data"
mkdir "processed_data\pq_cleaned_data"
mkdir "processed_data\growth_erosion_timepoints"
mkdir "processed_data\biomass_age"

:: --- Create Processed Images Folders ---
echo.
echo Creating Processed Images folders...
mkdir "processed_images"
mkdir "processed_images\grain_mask"
mkdir "processed_images\registered_images"
mkdir "processed_images\background_subtracted"
mkdir "processed_images\thresholded_images"
mkdir "processed_images\heatmap_images"
mkdir "processed_images\biomass_density_overlay"
mkdir "processed_images\growth_erosion_images\growth"
mkdir "processed_images\growth_erosion_images\erosion"
mkdir "processed_images\growth_erosion_images\net_visual"

:: --- Create Logs Folder ---
echo.
echo Creating Logs folder...
mkdir "logs"

:: --- Copy log templates into logs\ ---
:: An existing file is never overwritten, so running this file again
:: on an experiment cannot erase timestamps or offsets you already entered.
echo.
echo Copying log templates into logs...
call :copy_template "imaging_timestamp.xlsx"
call :copy_template "sensor_offset.xlsx"
call :copy_template "reactor_crop.xlsx"

:: --- Create Original Files Folder ---
echo.
echo Creating Original Files folder...
mkdir "original_images_readings"
mkdir "original_images_readings\Leica images"
mkdir "original_images_readings\ElveFlow data"

:: --- Create Docs Folder ---
echo.
echo Creating Docs folder...
mkdir "docs"

echo.
echo Folder structure created successfully within "%MAIN_PROJECT_PATH%"!
echo The 'analysis_scripts' folder is already in place.
echo.
pause
endlocal
goto :eof

:: ---------------------------------------------------------------
:: copy_template <file name>
:: Copies templates\<file name> into logs\ unless logs\ already has it.
:: ---------------------------------------------------------------
:copy_template
if exist "logs\%~1" (
    echo   logs\%~1 already exists, kept as it is.
) else if not exist "%TEMPLATES_PATH%%~1" (
    echo   WARNING: template not found: "%TEMPLATES_PATH%%~1"
) else (
    copy "%TEMPLATES_PATH%%~1" "logs\%~1" >nul
    echo   Copied %~1 into logs\
)
goto :eof
