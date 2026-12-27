COINFLIP  |  V1.25

I started Coinflip after reading the study of 350,757 tosses. How often would a fair coin give a result that far from halfway in one sample?

The study counted 175,421 heads and 178,079 landings on the starting side. These counts overlap. The researchers found a tendency to repeat the starting side that varied by person. With random starting sides they found no evidence of an overall preference for heads or tails.

The default threshold of 2,658 is the difference between the two counts. To compare their actual distances from halfway, use 42 for heads or 2,700 for same side. Coinflip assumes independent 50/50 trials. It cannot establish that a coin is fair.

START

Press Start for the standard run. For one sample enter 350,757 under Total coin flips. Duration and Stop at date and time start immediately. Test speed takes two seconds. Matching runs of at least 30 seconds improve estimates. Click Basic for blocks and batch size. Click Advanced to return to the planner.

Compare speeds filters and sorts measurements. The fastest cf/ms in the selected view is 100%. Use × for one row or Empty list for all. Undo and Redo work until you close the window. Time estimates are kept.

Use Seed in Advanced simulation settings or Run > Simulation seed to choose a fresh seed each run, generate a fixed random seed or enter one. Each method repeats its own sequence with the same seed, settings and fixed sample count.

Choose Binomial or Bit-Exact under Sampler, then select Method. BTPE x64 assembly is the default. Both BTPE methods draw a heads count directly. Bit-Exact counts individual bits. CLT defaults to K = 32. Use BTPE or Bit-Exact for rare events. Automatic workers use L² for Binomial, L for xoshiro256++ and 10L for Buffered RandomData, up to 4,096. L is the logical processor count. Manual choices stay fixed.

RESULTS

Read the largest distance from halfway and the chances for one sample and the whole run. Calculations and all three lossless formats keep half steps. The log uses completed samples after Stop. The fair-coin model gives the average wait, the time to a 50% chance and the probability of a hit by the displayed average wait. Check the sampler panel for unreachable thresholds. Analyse compares complete runs.

With Live graph off, the graph stays faded. The graph and statistics update when the run ends or you press Stop.

Save keeps the text log. Save sample data writes a separate binary file. The default .cfcomp chooses lossless packing based on flips per sample and run length. Use .cf16 for 16-bit words with extensions for large values, or .cfdata for older versions. For direct access, .data uses two bytes per sample with no header. It stores whole distances up to 65,535 from the midpoint rounded down. Old .cfpack files still open. Click the format panel for details and disk limits. Save before closing.

Use View for zoom and Fit to window. Hover over Maximize or Restore for Windows 11 Snap. Press Alt+T for seven fixed colours, including Amber. Choose Mild colours or Strong colours. Windows (follow system), Windows Light and Windows Dark use the Windows accent instead. Help includes the manual, worked example and offline study.

Bartoš et al., Journal of the American Statistical Association (2025)
https://doi.org/10.1080/01621459.2025.2516210
