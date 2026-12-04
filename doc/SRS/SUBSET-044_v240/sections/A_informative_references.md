# **Annex A INFORMATIVE REFERENCES**

Remarks:

- References are either specific (identified by data of publication, edition number, version number, etc.) or non-specific.

- For a specific reference, subsequent revisions do not apply.

- For a non-specific reference, the latest version applies. In the case of a reference to a EN, CENELEC, IEC or ICNIRP document, a non-specific reference implicitly refers to the latest version of that document.

- See sub-clause 3.2 for normative references.

<!-- end of page 79 -->

# **Annex B**

# **DIRECT SEQUENCE SPREAD SPECTRUM MODULATION (INFORMATIVE)**

## **B.1 Multi Path Environment for Euroloop Subsystem**

The Euroloop signal received by the Antenna Unit (AU) function is made up of replicas of the transmitted signal. These replicas have different amplitudes and delays as they reach the AU along different propagation paths. This leads to constructive and destructive interference of the signal components at the AU. Due to the frequency selectivity of this effect, narrowband signal suffer larger variations of their received signal amplitudes than their wideband signal counterparts as the destructing interference is limited to fractions of the whole signal bandwidth and therefore has only a minor influence on the transmission quality.

## **B.2 DSSS Principles**

Direct Sequence Spread Spectrum (DSSS) modulation with Code Division Multiple Access (CDMA) scheme is used to transmit the Euroloop signal from the Trackside to the On-board Equipment.

Spread spectrum waveforms are modulated twice. Once by using traditional modulation techniques such as PSK, FSK, etc. and then, for a second time with the wideband modulation of choice, i.e., Frequency Hopping (FH), Direct Sequence (DS) or Hybrid (FHDS). The wideband modulation tends to spread the signal energy over a wide range of frequencies.

CDMA denotes a scheme to distinguish different information channels in the code domain rather than in the time (Time Division Multiple Access, TDMA) or frequency (Frequency Division Multiple Access, FDMA) domain. This is equivalent in saying that information channels are distinguished by different spreading codes rather than by time slots or frequency channels. Hence, every channel simultaneously uses the full available spectrum.

<!-- Start of picture text -->
Data Baseband CDMA-Signal Data<br>SSCode SSCode<br>Synchronisation<br><!-- End of picture text -->

**Figure B- 1: CDMA Modulator and Demodulator**

## **B.3 Basic Transmitter Functionality Spread Spectrum Coding**

The DSSS modulator multiplies each bit of the data stream with a period of the spreading code, the SSCode, which has a length of Nc chips. This is a multiplication (binary EXNOR-operation) of two bit-streams where the SSCode has an Nc times higher bit rate than the data stream (see Figure B- 1). The resulting bandwidth of the modulated signal is much wider than the bandwidth of the original data signal.

Distinction has to be made between the chip rate Rc of the spreading sequence and the data rate Rd of the binary bit stream of the data signal.

<!-- end of page 80 -->

### **Modulation**

The SSCoded data signal is a base band signal. For transmission to the air gap (via Euroloop Leaky Cable) it is necessary to shift its spectrum to RF.

The base band signal for the ELS has a nominal chip rate of Rc = 4.51583 Mchip/s. This signal is multiplied by a Raw Carrier RC of frequency fc, which results in a shift of the signal spectrum to this centre frequency. In the case of the ELS, the centre frequency fc is equal to three (3) times the chip rate Rc (i.e. fc = 13.54750 MHz). Then the signal is band pass filtered to attenuate signal components above the frequency fc + Rc and below the frequency fc - Rc. This signal is then amplified and filtered before it is fed into the Euroloop Leaky Cable (ELC).

## **B.4 Basic Receiver Functionality**

### **Demodulation and Decoding Implementation**

The following part of this sub-clause provides a functional description of the DSSS demodulation in the form of a block diagram (Figure B- 2). The block diagram does not stipulate a mandatory way to realize the DSSS demodulation. Various arrangements of such a demodulator may be used to recover the transmitted signal.

<!-- Start of picture text -->
Loop Receiver (LR) Function<br>SSCode Set SSCode<br>Generator Set Delay of Path of Signal to be recovered<br>Function Clock<br>Despreading  Signal<br>(with Power PREF)<br>Correlator / DD Differential Data D<br>Distorted Loop Signal BPSK Demodulator Function Demodulator Data<br>(received from AU) (Multiply & Average) Function<br><!-- End of picture text -->

**Figure B- 2:Functions Associated with Demodulation**

### **SSCode Generator Function**

The SSCode generator function provides the SSCode required to de-spread the received Loop signal, the selection of the appropriate SSCode and its delays. The delays are synchronous to the ones of the received multi-path signals. The determination of the delay values usually require an acquisition and tracking algorithm (not shown in Figure B- 2). The acquisition performs the initial search of the SSCode delay(s). The tracking maintains synchronization between the delay(s) of the received SSCode(s) and the internally generated SSCode(s).

### **De-spreading**

De-spreading denotes the process of removing the spread spectrum code from the data stream. This is performed by multiplying each demodulated signal (see above) with the same spreading code used for the generation of the transmitted Euroloop signal. For the purpose of obtaining the originally transmitted data stream, the locally generated spreading code must be synchronous to the one of the received signal. Therefore, an acquisition and tracking circuit is required within the Loop Receiver (LR) to accomplish this task. Finally, the product of the two signals is summed up over the duration of the period of the spreading code to obtain the original data stream (see Figure B- 1).

<!-- end of page 81 -->

This operation corresponds to what is commonly called a correlation process and therefore the receiver is called a correlation receiver. The reference SSCode defines the channel which the receiver is expected to receive.

The correlator/BPSK demodulator function performs two tasks. It de-spreads the received Loop signal, and removes the BPSK modulation from the Euroloop signal received at the air gap Interface „AL1‟. The result is the Differential Data signal DD as shown in Figure 6-12 and Figure 6-13.

### **Demodulation**

The demodulation process is performed in two steps. First the received signal is multiplied by a signal identical to the RC in the transmitter. The resulting signal is then passed through a low-pass filter to get rid of the harmonics. This well known process shifts the signal spectrum back to base band.

The differential data demodulator function recovers the serial Data stream D from the Differential Data signal DD as shown in Figure 6-12 and Figure 6-13.

## **B.5 Robustness against Interference**

Figure B- 3 depicts signal spectra before and after the dispreading process within the receiver. Three cases are distinguished:

- de-spreading of a noisy Euroloop signal,

- de-spreading of a noisy Euroloop signal in the presence of a narrowband interferer, and de-spreading of a noisy Euroloop signal in the presence of an other Euroloop signal.

<!-- end of page 82 -->

**Before Demodulation** (Antenna Signal)

<!-- Start of picture text -->
After Demodulation<br>(Data Signal)<br><!-- End of picture text -->

<!-- Start of picture text -->
Case A:<br>Signal<br>No Interferences<br>Signal<br>Noise Noise<br>DS Receiver<br>Frequency f Frequency f<br>Case B:<br>Interference of a Narrowband Signal<br>Signal<br>Interference<br>Noise Signal Noise<br>DS Receiver<br>Interference<br>Frequency f Frequency f<br><!-- End of picture text -->

<!-- Start of picture text -->
Case C:<br>Interference of Signal B with another SSCode Signal<br>Noise Signal Noise<br>DS Receiver<br>Signal B<br>Signal B<br>Frequency f Frequency f<br><!-- End of picture text -->

**Figure B- 3: Spectral Behaviour of CDMA Signals**

The left side of Figure B- 3 shows the spectrum of the received signal at the input of the AU. The right side shows the spectrum of the demodulated data signal.

- **Case A:** Normal operation without interference of other signals

- **Case B:** A narrowband interfering signal is present within the band of the spread spectrum signal. The DSSS demodulation spreads the power of the narrowband interfering signal over the whole receiver bandwidth while the spectrum of the wanted signal collapses to a narrow frequency range. The subsequent narrowband low-pass filter passes the whole power of the wanted signal but only a fraction of the power of the unwanted inter-

<!-- end of page 83 -->

fering signal. This causes the signal-to-interference signal power to increase at the output of the correlator accordingly.

- **Case C:** This time, the interfering signal is another DSSS signal with a different SSCode (Interfering Signal B on a different “Code”-Channel). Proper selection of the spreading codes allows keeping the cross-correlation between different spreading codes to a minimum. Accordingly the interfering DSSS signal with a different spreading code than the one used for generating the wanted signal will be very much attenuated. This feature allows sharing the RF frequency band simultaneously among different users as the distinction between the channels is based on the orthogonality of the codes rather than time or frequency slots.

## **B.6 Processing Gain**

For a DSSS, random binary data with a rate Rd bits per sec (bps) is multiplied (e.g. realised with an EXOR Gate) by a pseudorandom binary waveform, which is at much higher rate and it provides the frequency spreading operation. This Pseudo-Noise (PN) binary source outputs symbols called chips at a constant chip rate Rc chips per sec (cps). This is a random noise like signal, and hence the name PN signal. The chip rate is always higher than the bit rate, and the ratio of the chip rate to the bit rate in dB is defined as the Processing Gain PG.

PG = Rc/Rd i.e., 26.7 dB.

The PG can be viewed as Signal-to-Interference Ratio (SIR) at the receiver after the de-spreading operation (removal of PN). The larger the overall bandwidth used, the higher the PG assuming a constant data rate. A higher PG implies greater immunity against interference. Direct sequence spread spectrum signals can actually operate at negative signal to interference ratios given that the processing gain is large enough.

## **B.7 Properties of Spreading Codes**

In general, the CDMA chip sequences are assumed to be statistically independent, and identically distributed random processes, i.e. Bernoulli sequences. Thus the sequences used for the generation of spread spectrum signals should have the same key “randomness" properties as a truly random Bernoulli sequence. These key properties, the three randomness postulates of Golomb can be characterised as follows:

**Balance Property:** Relative frequencies of “0" and “1" are each 1/2. **Run Property** : Run lengths (of zeros or ones) are as expected in a Bernoulli sequence.

**Shift Property:** If the random sequence is shifted by any nonzero number of elements, the resulting sequence will have an equal number of agreements and disagreements with the original sequence.

In practice, especially the short code period CDMA sequences are designed to have low time cross-correlation, so they are only quasi-orthogonal and thus the sequences in short code CDMA systems are not statistically independent. With longer code period, the CDMA sequences behave more like Bernoulli sequences. The long-code CDMA systems are in fact sometimes called (pseudo)random (R-CDMA) systems as opposed to short-code deterministic (D-CDMA) systems.

The above three properties of spreading codes are usually not met completely. The remaining amount of DC (balance property) within the spreading codes limits the dynamic range of the receiver. The degree of orthogonality (run and shift property) of the chosen spreading codes limit the co-channel rejection and by this the receiver‟s ability to discriminate between different Euroloop signals.

<!-- end of page 84 -->

## **B.8 Orthogonality**

Orthogonal codes have zero cross-correlation! They may seem to be attractive to replace PN codes which have non-zero cross-correlations but in practice the situation is quite different. The cross-correlation value is zero only when there is no offset between the codes. In fact, they have large cross-correlation values with different offsets, much larger than PN codes. The autocorrelation property is usually not good either. Orthogonal codes have an application in perfectly synchronized environments such as in the forward link of mobile communications.

## **B.9 Even and Odd Cross Correlation**

The difference between even and odd cross-correlation becomes clear if one considers a spread spectrum system where a sequence is produced from a PN sequence through modulation by a data sequence. Then the odd (resp. even) cross-correlation occurs when the consequent data bits are the different (resp. the same).

## **B.10 Receiver Performance**

Two types of unwanted signals may compromise the co-channel characteristic of the receiver:

- Insertion / cross talk of an Euroloop signal from a parallel Euroloop.

- Expected Euroloop signal with a different delay with respect to the wanted signal caused by multi-path propagation.

The processing gain and the degree of orthogonality characterise the achievable co-channel rejection between Euroloop signals transmitted in the vicinity of one another using different spreading codes. Larger PG and the better orthogonality between the spreading codes increases the cochannel rejection ratio of the receiver.

This translates into requirements for auto- and cross correlation properties within the used set of SSCodes and all pairs of SSCodes within this set:

- For each possible pair of spreading code the values of the even and odd cross correlation functions should be as low as possible for all delay offsets.

- For each SSCode itself the autocorrelation function should be as low as possible for all delay offsets, except for a delay offset zero where the value is maximum and amounts to the power of the SSCode signal.

## **B.11 Methods for SSCode Evaluation**

### **Arbitrary Gold Codes**

There are several possibilities to find a set of spreading codes with suitable correlation and cross correlation properties. Arbitrary Gold Codes Given a preferred pair of sequences of period n = 2<sup>N</sup> – 1 where N denotes the number of stages of the shift register used to generate the code. We can construct a new family of sequences by taking the modulo-2 sum of the pair of sequences with the n cyclically shifted versions of one sequence or vice versa. Thus, we obtain n new periodic sequences with period n. If we include also the original sequences we obtain a family of n + 2 sequences. The resulting sequences are called Gold sequences.

The cross-correlation function for any pair of sequences in the family of Gold Sequences generated with a given preferred pair was proven by Gold to be three-valued with possible values {-1, -2<sup>(m+1)/2</sup> - 1, 2<sup>(m+1)/2</sup> - 1}. The gold codes from “different” Gold code groups have bad correlation properties, even when synchronised.

<!-- end of page 85 -->

The rules to generate so-called Arbitrary Gold-Codes would guarantee such properties, but only for sets of codes with lengths of 2<sup>N</sup> -1 (N = integer). Unfortunately for the ELS such lengths are not suitable. The code length was decided to be Nc = 472. Furthermore the inverse of each code (socalled odd code) has also to be accepted as a suitable code. This is due to the fact that modulation of a binary data bit 1 leads to the code itself and modulation of a 0 leads to the inverse code (EXNOR-operation of data bit and code).

The rules for finding arbitrary Gold-Codes are therefore not sufficient.

A Method for finding SSCodes with good odd behaviour in addition to the other requirements is to generate different Gold-Codes and to pick a sub-set of these codes by random search within the code-set of spreading codes.

### **Kasami Algorithm**

A similar procedure used in the generation of Gold sequences can be applied to generate a smaller set of M = 2<sup>m/2</sup> binary sequences of period n = 2<sup>m</sup> -1, where m is even. In this procedure, we begin with an m-sequence s and we form a binary sequence r by taking every 2<sup>m/2</sup> + 1 bit of s. In other words, the sequence r is formed by decimating s by 2<sup>m/2</sup> + 1. It can be verified that the resulting r is periodic with period 2<sup>m/2</sup> - 1. Now, by taking n = 2<sup>m</sup> - 1 bits of the sequences s and r, we form a new set of sequences by adding, modulo-2, the bits from s and all 2<sup>m/2</sup> - 2 cyclic shifts of the bits from r. By including s in the set, we obtain a set of 2<sup>m/2</sup> binary sequences of length n = 2<sup>m</sup> - 1. These are called the (small set of) Kasami sequences.

The autocorrelation and cross-correlation functions of these sequences take on values from the set {-1, -(2<sup>m/2</sup> +1), 2<sup>m/2</sup> -1} . Hence, the maximum cross-correlation value Rcc for any pair of sequences from the set is

Rcc = 2<sup>m/2</sup> + 1.

### **Genetic Algorithm**

To find spreading codes with the desired length of Nc for ELSs, a large set of arbitrary spreading codes was generated and then tested for the different requirements. A genetic algorithm was used for extracting favourable spreading codes. Due to the fact, that the algorithm can evaluate the required properties, the spreading codes found by this random approach are equally well suited for the use in a DSSS-System as a Kasami-Code. But they may be designed to the required Code length.

## **B.12 Distortions of the Euroloop Signal in the Air Gap**

Although the current in the Euroloop Leaky Cable directly transforms into magnetic field and its coupling factor hardly depends on frequency, the shape of the spectrum of the magnetic field in the air gap strongly depends on

- the propagation environment,

- the position (x) along the track,

- the spreading code of the Loop signal,

- the type of the Euroloop Leaky Cable, and

- the positioning of the Euroloop Leaky Cable along the track.

As a consequence, the spectrum of the magnetic field in the air gap is distorted. Therefore, the undistorted spectrum of the Euroloop signal can only be measured at Interface „CAL‟.

<!-- end of page 86 -->
