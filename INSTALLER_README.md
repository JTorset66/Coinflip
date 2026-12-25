COINFLIP  |  V1.24

I started Coinflip after reading the study of 350,757 tosses. How often would a fair coin give a result that far from halfway in one sample?

The study counted 175,421 heads and 178,079 landings on the starting side. These counts overlap. The researchers found a tendency to repeat the starting side that varied by person. With random starting sides they found no evidence of an overall preference for heads or tails.

The default threshold of 2,658 is the difference between the two counts. To compare their actual distances from halfway, use 42 for heads or 2,700 for same side. Coinflip assumes independent 50/50 trials. It cannot establish that a coin is fair.

START

Press Start for the standard run. For one sample enter 350,757 under Total coin flips. Duration and Stop at date and time start immediately. Test speed takes two seconds. Matching runs of at least 30 seconds improve estimates. Click Basic for blocks and batch size. Click Advanced to return to the planner.

Choose Binomial or Bit-Exact under Sampler, then select Method. BTPE exact draws a heads count directly. Bit-Exact counts individual bits. CLT is approximate and can miss rare events. Automatic workers use L² for Binomial, L for xoshiro256++ and 10L for Buffered RandomData, up to 4,096. L is the logical processor count. Manual choices stay fixed.

RESULTS

Read the largest distance from halfway and the chances for one sample and the whole run. An odd flip count leaves a half step, kept in calculations and .cfdata. The log uses completed samples after Stop. Average wait assumes the measured speed. Analyse compares complete runs.

Save keeps the text log. Save sample data writes a separate binary file. Check its size first. Results stay local. Save before closing.

Use View for zoom and Fit to window. Hover over Maximize or Restore for Windows 11 Snap. Alt+T opens Theme. Help includes the manual, worked example and offline study.

Bartoš et al., Journal of the American Statistical Association (2025)
https://doi.org/10.1080/01621459.2025.2516210
