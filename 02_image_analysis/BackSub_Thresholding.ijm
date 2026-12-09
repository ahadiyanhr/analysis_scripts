// ------------------ PARAMETERS ------------------
radius_outliers = 10;
threshold_outliers = 40;
threshold_method = "Otsu dark";
// ------------------------------------------------------
// Find all folders
// FIX: new layout. This macro now sits one folder below analysis_scripts
// (for example analysis_scripts\02_image_analysis\), so the experiment folder is TWO
// levels up from the macro, not one. The macro's own location is used when
// Fiji reports it; otherwise the "current" folder is assumed to be the
// macro's folder, as before.
macroFile = getInfo("macro.filepath");
if (macroFile != "" && macroFile != "null" && File.exists(macroFile)) {
    currentDir = File.getParent(macroFile);
} else {
    currentDir = getDirectory("current");
}
parentDir = File.getParent(File.getParent(currentDir));   // FIX: was File.getParent(currentDir)
inputDir = parentDir + "\\processed_images\\registered_images" + File.separator;
maskDir = parentDir + "\\processed_images\\grain_mask" + File.separator;

homeDir = getDirectory("home");
desktopDir =  File.separator;
backSubDir = homeDir + "Desktop" + "\\background_subtracted" + File.separator;
ThreshDir = homeDir + "Desktop" + "\\thresholded_images" + File.separator;
File.makeDirectory(backSubDir);
File.makeDirectory(ThreshDir);

// Loop to find next available output folder
i = 1;
while (true) {
    index = IJ.pad(i, 2); // pad with 0 to 2 digits
    folderName = "biomass_images_" + index;
    outputDir = ThreshDir + folderName + File.separator;
    
    if (!File.exists(outputDir)) {
        // Folder does not exist – create it
        File.makeDirectory(outputDir);
        break;
    }
    i++;
}

filelist = getFileList(maskDir);
for (i = 0; i < lengthOf(filelist); i++) {
    if (endsWith(filelist[i], "inverted_mask.tif")) { 
        open(maskDir + File.separator + filelist[i]);
        rename("Mask");
    } 
}

// Get list of all images
list = getFileList(inputDir);
bfList = newArray();
for (i=0; i<list.length; i++) {
    if (endsWith(list[i], ".tif") && indexOf(list[i], "ch00") != -1) {
        bfList = Array.concat(bfList, list[i]);
    }
}

nFiles = bfList.length;

// Create sortable keys using numeric time index
sortKeys = newArray(nFiles);
sortedList = newArray(nFiles);

for (i = 0; i < nFiles; i++) {
    name = bfList[i];

    // Find time index between "t" and "_"
    uscore = indexOf(name, "_");
    tIndex = substring(name, 1, uscore);  // from after "t" to "_"
    tNum = parseInt(tIndex);

    // Make fixed-width numeric key + original filename
    sortKeys[i] = IJ.pad(tNum, 5) + "|" + name;
}

// Sort keys alphabetically, which now works because numbers are padded
Array.sort(sortKeys);

// Recover filenames in numeric order
for (i = 0; i < nFiles; i++) {
    sep = indexOf(sortKeys[i], "|");
    bfList[i] = substring(sortKeys[i], sep + 1);
}

// Load reference image (t=0)
open(inputDir + bfList[0]);
rename("refImage");
run("Enhance Contrast...", "saturated=0.35 normalize");
selectWindow("refImage");

// Start processing loop from t=1 to end
for (i = 1; i < nFiles; i++) {
    
    // Open current time t image
    open(inputDir + bfList[i]);
    print(bfList[i]);
    rename("currImage");
    run("Enhance Contrast...", "saturated=0.35 normalize");
    
    // Subtract: current - reference
    imageCalculator("Subtract create", "refImage", "currImage");
    rename("subtracted");
    
    // Remove grains using mask
    imageCalculator("AND", "subtracted","Mask");
    
    // Remove outliers
    run("Remove Outliers...", "radius=" + radius_outliers + " threshold=" + threshold_outliers + " which=Bright");
    
    // Enhance contrast again after outlier removal
    run("Enhance Contrast...", "saturated=0.35 normalize");
    
    // Rename image
    num = IJ.pad(i, 3); // pad with leading zeros: 01, 02, etc.
    rename("Image_" + num);
    
    // Save background subtracted image
    if (i == 1) {
    	saveAs("Tiff", backSubDir + "Image_00.tif");    	
    }
    saveAs("Tiff", backSubDir + "Image_" + num + ".tif");
    
    // Thresholding
    setAutoThreshold(threshold_method);
    setOption("BlackBackground", true);
    run("Convert to Mask");   
    
    // Save thresholded image
    if (i == 1) {
    	saveAs("Tiff", outputDir + "Image_00.tif");    	
    }
    saveAs("Tiff", outputDir + "Image_" + num + ".tif");
    
    // Close current images to free memory
    close("currImage");
    close("subtracted");
    close("Image_" + num + ".tif");
}

// Close reference image after loop
close("refImage");
close("Mask");

// Format the parameter content
getDateAndTime(year, month, week, day, hour, min, sec, msec);
paramText = "Saved on Date: "+day+"/"+month+"/"+year+"  Time: " +hour+":"+min+":"+sec + "\n";
paramText += "Parameters for this biomass occupation results:\n\n";
paramText += "radius_outliers = " + radius_outliers + "\n";

// Set output path and filename
paramFile = backSubDir + "subtraction_parameters.txt";
File.saveString(paramText, paramFile);

paramText += "threshold_outliers = " + threshold_outliers + "\n";
paramText += "threshold_method = \"" + threshold_method + "\"\n";

// Set output path and filename
paramFile = outputDir + "thresholding_parameters.txt";
File.saveString(paramText, paramFile);

print("Done: All Biomass Occupation saved into folder");


// Get biomass image list and sort it
//fileList = getFileList(outputDir);
//Array.sort(fileList);

//// Step 3: Create 'growth' and 'decay' folders in same root
//growthDir = outputDir + "growth_images/";
//decayDir = outputDir + "decay_images/";
//File.makeDirectory(growthDir);
//File.makeDirectory(decayDir);
//
//// Step 4: Loop over image pairs
//for (i = 0; i < fileList.length - 2; i++) {
//    file1 = fileList[i];
//    file2 = fileList[i + 1];
//    
//    open(outputDir + file1);
//    image1 = getTitle();
//    
//    open(outputDir + file2);
//    image2 = getTitle();
//
//    // Compute growth: img2 - img1
//    imageCalculator("Subtract create", image2,image1);
//    
//    // Rename mask
//    num = IJ.pad(i+1, 2); // pad with leading zeros: 01, 02, etc.
//
//    saveAs("Tiff", growthDir + "Image_" + num + ".tif");
//
//    // Compute decay: img1 - img2
//    imageCalculator("Subtract create", image1,image2);
//    
//    saveAs("Tiff", decayDir + "Image_" + num + ".tif");
//    close("Image_" + num + ".tif");
//    close("Image_" + num + "-1.tif");
//    close();
//}

print("Done: All Growth and Decay images saved.");
