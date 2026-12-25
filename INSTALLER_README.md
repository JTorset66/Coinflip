COINFLIP   |   V1.21

HOW COINFLIP STARTED

I read a paper about 350,757 coin flips and wondered how often a fair coin could give a result that far from halfway in one try. I started with that question. Now I can repeat the test as many times as I like and compare different ways of running it.

The researchers counted 175,421 heads. They also counted 178,079 tosses where the starting side came up again. If a coin starts tails up and lands tails up, that counts towards the second total only.

The authors found a tendency for the starting side to come up again. The size of that effect varied from person to person. When the starting side was chosen at random, the authors found no evidence of an overall preference for heads or tails. Both findings can hold at the same time.

Both counts come from the same tosses. They overlap. A toss that starts and ends heads up counts in both. The difference of 2,658 is neither count's distance from halfway. Using 2,658 in Coinflip asks about a distance from halfway of that size. It does not calculate the chance of the difference between the two study counts.

The manual shows how to check each distance separately. The model assumes independent tosses and a 50/50 chance each time. It tells you how often you might see a result that far from halfway under those assumptions. It cannot tell you the probability that a particular coin is fair.

Open Help > 350,757 flips study (PDF) for the published paper. It works offline. The user manual explains the results, including why one unusual sample is easier to find when you have billions of tries.

TRY IT

Leave the settings as they are and press Start. Each sample has 350,757 flips. At the end, look for the largest distance from halfway. Run it again and compare the two averages and the two largest distances.

For a single sample, set Worker policy to Custom. Put 1 in Workers, Blocks per worker and Samples per block. Reset brings the settings back.

WHICH METHOD?

Bit-Exact generates one bit for each coin flip. Binomial draws the number of heads directly. BTPE exact is the default. CLT is a rough estimate and can miss rare results.

Automatic by sampler uses one worker per logical processor for xoshiro256++, ten for buffered RandomData and the square of the processor count for Binomial. The limit is 4,096. If you pick a worker count yourself, it stays put when you change methods.

READING THE RESULTS

The biggest distance is measured in heads. With an odd number of flips the display leaves out the final half, and the calculations keep it. Standard deviations show two decimal places.

The chances at the bottom of the log assume a fair coin. Look at both the chance for one sample and the chance of seeing it at least once in the whole run. If you stop early, the program uses the samples you finished. The average waiting time assumes the same speed. It is no promise of when you will see a hit.

WINDOW, COLOURS AND FILES

On Windows 11, hold the pointer over Maximize or Restore and pick the part of the screen you want to use. Open Theme or press Alt+T to choose a colour. Coinflip remembers your choice.

Use View to change the writing and the size of the controls. Fit to window follows your monitor and the room available. Turn it off if you prefer a fixed zoom. Save keeps a text log. Save sample data writes a separate file for the graph. Choose .cfdata to keep the half steps.

Help > User manual includes a worked example and the references behind the calculations. Help > 350,757 flips study (PDF) opens the paper by Bartoš and colleagues in the Journal of the American Statistical Association, 2025.
https://doi.org/10.1080/01621459.2025.2516210

Your results stay on your computer. Save any log you want to keep before closing.
