# **7 ON-BOARD EUROLOOP SUBSYSTEM**

## **7.1 Architectural Layout**

The modules of the On-board Equipment are shown in Figure 7-1. It shall consist of the following functions:

- the Antenna Unit (AU) function,

- the Loop Receiver (LR) function, and

- the Loop Decoder (LD) function.

The Loop Transmission Module (LTM) function consists of the LR, and the LD. The Balise Transmission Module (BTM) function and the LTM function should preferably share a common Antenna Unit (AU) function, see Figure 7-1 and Figure 5-2. Some constraints on antenna installation are defined in SUBSET-036 [N6] and SUBSET-040 [N15].

<!-- Start of picture text -->
ERTMS / ETCS Kernel<br>On-board Equipment (OE) Function<br>LTM Function<br>Loop Loop<br>Interface 'VL'<br>Decoder (LD) Receiver (LR)<br>Kernel Function Function<br>Interface<br>Antenna Unit<br>(AU) Function<br>'AL4' Activa- 'AL1' Air Gap<br>tion Signal Interface<br><!-- End of picture text -->

**Figure 7-1: On-board Equipment of Euroloop Subsystem**

<!-- end of page 64 -->

## **7.2 Functional Requirements**

### **7.2.1 Loop Receiver Function**

The data signal (serial binary bit stream) as generated in the LEU shall be retrieved from the Euroloop signal received at the air gap Interface „AL1‟, and decoded data shall be transmitted to the ERTMS/ETCS Kernel function.

### **7.2.2 Loop Decoder Function**

The Loop Decoder function shall decode the data signal (serial binary bit stream) received form the Loop Receiver according to SUBSET-036 [N6], i.e., extracting the User Bits of the information coded according to the Eurobalise Coding Strategy detailed in SUBSET-036 [N6].

<!-- end of page 65 -->

## **7.3 Air Gap Interfaces**

### **7.3.1 Overview**

Figure 7-2 shows the two air gap interfaces of the On-board Equipment:

- Interface „AL1‟ for the transmission of the Euroloop signal from the Trackside Equipment function to the On-board Equipment function.

- Interface „AL4‟ for the transmission of the activation signal from the On-board Equipment function to the Trackside Equipment function.

<!-- Start of picture text -->
Kernel Interface<br>On-board Equipment (OE) Function<br>LTM Function<br>Loop Decoder Loop Receiver<br>(LD) Function (LR) Function<br>'VL' Interface<br>Antenna Unit<br>(AU) Function<br>'AL4' 'AL1'<br>Activation Signal Air Gap Interface<br><!-- End of picture text -->

**Figure 7-2: Air Gap Interfaces of On-board Equipment**

### **7.3.2 Interface „AL1‟ - Air Gap Interface**

With reference to Figure 7-3, the On-board Equipment shall comply with all its requirements provided that the magnitude of the z-component Hz of the magnetic field strength H of the wanted Euroloop signal at the reference position in the air gap (see sub-clause 5.5) is

76 dB A/m as upper limit for the On-board Equipment, and 23 dB A/m as lower limit for the On-board Equipment

within the 3dB resolution bandwidth of 4.5 MHz centred at the centre frequency fc of the Euroloop signal (see sub-clause 6.7.5). The limits stated above include a margin of

### **3 dB that accounts for the influence of the presence of the train.**

Figure 7-3 illustrates these limits.

<!-- end of page 66 -->

<!-- Start of picture text -->
Magnitude of z-Component of<br>Magnetic Field Strength<br>Upper limit of field<br>76 dBμA/m strength accounting<br>3 dB (Margin accounting for influences of train.)<br>73 dBμA/m for influence of train<br>Upper limit of field<br>strength<br>Received signal range for<br>On-board Equipment:  53 dB<br>Lower limit of field<br>strength<br>26 dBμA/m Lower limit of field<br>3 dB (Margin accounting for influences of train.)<br>23 dBμA/m strength accounting<br>for influence of train.<br><!-- End of picture text -->

**Figure 7-3: Limits of the Magnitude of the z-Component Hz of the Magnetic Field Strength H with Margins for On-board Equipment**

<!-- end of page 67 -->

### **7.3.3 Interface „AL4‟ – Activation Signal**

The On-board Equipment shall provide the activation signal compliant to the requirements specified in SUBSET-036 [N6] for the Tele-powering signal of frequency 27.095 MHz 5 kHz (CW or toggling) on the air gap Interface „AL4‟.

The subsequently listed requirements apply for the contact zone of the air gap Interface „AL4‟ specified in sub-clause 6.10.7.

- The magnitude L Lx2 Ly2 Lz2 of the activation signal at the location of the air

gap Interface „AL4‟, i.e. in the “trackside free air environment”, shall comply with

**L 0.1 nVs** ,

where Lx<sup>,</sup> Ly<sup>, and</sup> Lz<sup>denote, respectively, the corresponding components in the direc-</sup> tions of the x-, y-, and z-axis (see sub-clause 5.5.1). The magnetic fluxes Lx<sup>,</sup> Ly<sup>, and</sup> Lz shall be measured

- with the Reduced Size Reference Loop (RSRL) specified in sub-clause 6.12.3.2. Please observe the orientation of the RSRL specified in sub-clause 6.12.3.2.

- within a bandwidth of 10 kHz centred at 27.095 MHz.

- in the “trackside free air environment”, i.e. in the absence of any metal objects in the vicinity of the measurement locations. The measurement locations shall coincide with the nominal installation position of the ELC in the inner or outer foot of the rail as specified in sub-clause 6.10.7.

   - while varying the mounting, i.e. pitch, yaw, tilt, etc. of the Antenna Unit function surrounded by its metallic box (see SUBSET-085, [N11]) within the limits stated in SUBSET-085 [N11] to obtain the minimum magnetic flux L<sup>at the measurement locations</sup> specified above.

- The deviation of the magnetic flux OE<sup>from the Antenna Unit, due to debris and proximity of</sup> conductive material, relative to the magnetic flux form in free air, shall be considered by the Antenna Unit design.

- Debris and the proximity to conductive material may influence the efficiency of the Antenna Unit itself. Such influence shall be within the specified limits for the performance of the Antenna Unit.

- The measurement procedure to test the On-board Equipment‟s capability to provide the required magnetic flux L<sup>is specified in SUBSET-103 [N5].</sup>

<!-- end of page 68 -->

## **7.4 Kernel Interface**

### **7.4.1 Overview**

Figure 7-4 shows the location of the Kernel Interface of the On-board Equipment.

<!-- Start of picture text -->
ERTMS / ETCS Kernel<br>Kernel Interface<br>On-board Equipment (OE) Function<br>LTM Function<br>Loop Decoder Loop Receiver<br>(LD) Function (LR) Function<br>'VL' Interface<br>Antenna Unit<br>(AU) Function<br>'AL4' 'AL1'<br>Activation Signal Air Gap Interface<br><!-- End of picture text -->

**Figure 7-4: Kernel Interface of On-board Equipment**

This interface of the LTM Function is used to send and receive data, respectively, to and from the ERTMS/ETCS Kernel.

### **7.4.2 Functional Requirements**

It is not standardized but it shall be able to transfer three categories of data:

- Send the received Loop telegram towards the ERTMS/ETCS Kernel. The message format is according to chapter 8 of SUBSET-026[N10].

- Receive particular information such as the Spread Spectrum Code Number (Q_SSCODE) from the ERTMS/ETCS Kernel. For details on the subject see chapter 7 [N9] and chapter 8 [N10] of SUBSET-026. This information is provided by the End of Loop Marker (EOLM) located near the beginning of the Loop section to the ERTMS/ETCS Kernel. The ERTMS/ETCS Kernel then transfers only the Q_SSCODE to the Loop Receiver (LR).

### **7.4.3 Information Sent by EOLM to On-board Equipment**

According to chapter 7 of SUBSET-026 [N8] the EOLM sends the Q_SSCODE before the beginning Loop section to the On-board Equipment to prepare it for the reception of the Loop telegrams.

### **7.4.4 Timing Requirements**

The timing requirements on system level are specified in the Performance Requirements for Interoperability, SUBSET-041 [N16].

<!-- end of page 69 -->

## **7.5 Interface „VL‟ – Test Interface**

### **7.5.1 Overview**

This is an interface used for testing various properties of the LTM function. In particular, it includes a specific subset designed for testing the On-board functionality of the Euroloop. The interface is not required to be integrated in the operational equipment. If the interface is not integrated into the operational equipment, a company specific adapter (allowed to be external to the operational equipment) shall be used for providing the standardised interface. A detailed description of Interface „VL‟ is given in “Test Specification for Euroloop” SUBSET-103 [N5].

This Interface incorporates the subsequent signals:

- Demodulated output data of the Loop Receiver with associated clock signal.

- Transmit (LR_TXD) and receive (LR_RXD) control line signals between the LTM Function and the ERTMS / ETCS Kernel Function allowing to instruct the Loop Receiver about the Q_SSCODE to be used.

Figure 7-5 shows the location of the Interface „VL‟ of the On-board Equipment.

<!-- Start of picture text -->
Kernel Interface<br>On-board Equipment (OE) Function<br>LTM Function<br>Loop Decoder Loop Receiver<br>(LD) Function (LR) Function<br>'VL' Interface<br>Antenna Unit<br>(AU) Function<br>'AL4' 'AL1'<br>Activation Signal Air Gap Interface<br><!-- End of picture text -->

**Figure 7-5: Interface „VL‟ of On-board Equipment**

### **7.5.2 Receiver Performance Requirements**

The receiver performance parameters apply for all SSCodes listed in Table F- 1 of Annex F.

Additionally, all receiver parameters apply for the full dynamic range of the On-board Equipment as specified in sub-clause 7.5.2.1.2 and 7.5.2.1.3 for the z-component Hzw-Euroloop of the wanted Euroloop signal.

The magnetic field strengths of the wanted and unwanted Euroloop signal shall be measured within the 3 dB resolution bandwidth of 3 MHz centred on the centre frequency fc of the Euroloop signal.

<!-- end of page 70 -->

### **7.5.2.1 Dynamic Range of On-board Equipment**

### **7.5.2.1.1 General**

The dynamic range of the On-board Equipment is defined by the range of the received magnitudes of the z-component of the magnetic field strength in the air gap of a properly modulated Euroloop signal which will, without interference, produce after demodulation a data signal with a **BERDR of 1 10**<sup>**-4**</sup> or smaller.

### **7.5.2.1.2 Sensitivity**

The On-board Equipment‟s sensitivity shall be **HSENS 23 dB A/m** (see also sub-clause 7.3.2).

### **7.5.2.1.3 Error Behaviour at High Wanted Input Signal Level**

The upper limit for the dynamic range of the On-board Equipment shall be **HUL 76 dB A/m** (see also sub-clause 7.3.2).

### **7.5.2.2 Distortion Immunity**

The Distortion Immunity (DI) is a requirement for the On-board Equipment to receive a wanted distorted Euroloop signal without exceeding a given degradation. This measurement is in terms of the type of signal distortion encountered within the trackside environment and the magnitude of the magnitude of the z-component of the magnetic field strength of the wanted Euroloop signal.

The degradation limit is defined by the Bit Error Ratio **BERDI = 2.0 × 10**<sup>**-4**</sup> which shall not be exceeded.

### **7.5.2.3 Inter-modulation Immunity**

The Inter-Modulation Immunity (IMI) is a requirement for the On-board Equipment to receive a wanted modulated Euroloop signal without exceeding a given degradation due to the presence of two or more unwanted signals with specific and different frequency relationships to the wanted Euroloop signal frequency. This measurement is in terms of the magnitude of the z-component of the magnetic field strength of the wanted and unwanted signals.

For the purpose of the present test exactly two (2) unwanted monochromatic signals shall be considered. The frequencies fu1 and fu2 of the two unwanted monochromatic signals shall be fu1 = 4.5 MHz and fu2 = 27.095 MHz. The magnitude H of the z-component Hz of the magnetic field strength, Hzu,IM, of the two unwanted monochromatic signals shall be equal.

The degradation limit is defined by the Bit Error Ratio **BERIMI = 2.0 × 10**<sup>**-4**</sup> which shall not be exceeded.

The inter-modulation immunity level shall be **Hzu,IM**

**76 dB A/m** .

<!-- end of page 71 -->

### **7.5.2.4 Co-Channel Rejection**

### **7.5.2.4.1 General**

The co-channel rejection is a requirement for the On-board Equipment to receive a wanted modulated Euroloop signal without exceeding a given degradation due to the presence of one (1) unwanted signal located within the same frequency band as the wanted signal. This measurement is in terms of magnitude of the z-component of the magnetic field strength of the wanted and unwanted Euroloop signals.

### **7.5.2.4.2 Co-Channel Rejection for Narrowband Signal**

The unwanted signal shall be a monochromatic signal whose frequency fu equals the centre frequency fc of the Euroloop system. This signal shall be represented by the magnitude of the z- component of the magnetic field strength Hzu,CRNB.

The degradation limit is defined by the Bit Error Ratio **BERCRNB = 2.0 × 10**<sup>**-**4</sup> which shall not be exceeded.

The co-channel rejection for narrowband signals ACRNB is defined by Hzu-CRNB / Hzw_Euroloop of the wanted and unwanted signals. The interferer level shall be within the specified dynamic range.

The Co-channel Rejection for Narrow Band (CRNB) signals shall be

### **7.5.2.4.3 Co-Channel Rejection of Other Euroloop Signal**

The unwanted signal shall be an undistorted Euroloop signal with an SSCode that differs from the wanted Euroloop signal. This signal shall be represented by the magnitude of the z-component of the magnetic field strength Hzu-Euroloop.

For the purpose of the present document only one (1) unwanted Euroloop signal shall be considered.

The degradation limit is defined by the Bit Error Ratio **BERCRWB = 2.0 × 10**<sup>**-4**</sup> which shall not be exceeded.

The co-channel rejection for wideband signals ACRWB is defined as the ratio of

Hzu-Euroloop / Hzw-Euroloop

of the wanted and unwanted signals.

The Co-channel Rejection for Wideband (CRWB) signals shall be

<!-- end of page 72 -->

### **7.5.2.5 Blocking**

The blocking is a requirement for the On-board Equipment to receive a wanted modulated Euroloop signal without exceeding a given degradation due to the presence of an unwanted modulated or un-modulated signal at any other frequency outside an exclusion band of 13.0 MHz below and above the centre frequency fc of the wanted Euroloop signal. This measurement is in terms of magnitude of the z-component of the magnetic field strength of the wanted (Hzw_Euroloop) and unwanted (Hzu_Blocking) signals.

For the purpose of testing only one (1) unwanted monochromatic signal in the frequency-range 27.115 MHz to 30 MHz shall be considered.

The degradation limit is defined by the Bit Error Ratio **BERBlocking = 2.0 × 10**<sup>**-4**</sup> which shall not be exceeded.

The blocking capability shall be **Hzu_Blocking 80 dB A/m** .

### **7.5.2.6 Dynamic Receiver Performance**

The Dynamic Receiver Performance (DRP) is a requirement for the On-board Equipment to receive a wanted modulated Euroloop signal without exceeding a given degradation provided that the amplitude of the wanted Euroloop signal fluctuates periodically with a linear triangular shape between 2239 A/m and 40 A/m with a fundamental frequency of 25 Hz. Additionally, the receiver shall cope with unintentional amplitude modulation of at least 8 %.

The degradation limit is defined by the Bit Error Ratio **BERDRP = 2.0 × 10**<sup>**-4**</sup> which shall not be exceeded.

### **7.5.2.7 Multipath Dynamic Performance**

The Multipath Dynamic Performance is a requirement for the On-board Equipment to receive a wanted modulated and dynamically distorted Euroloop signal without exceeding a given degradation.

The dynamically distorted Euroloop signal shall contain two copies of identically modulated and coded Euroloop signals that feature propagation delays of 0 ns and 500 ns. The z-component of the magnetic field strengths of these two Euroloop signals shall fluctuate periodically as specified in Figure 7-6.

<!-- Start of picture text -->
z-Component of Magnetic Field<br>Strength<br>Time Period TMP<br>2239 A/m<br>Multipath<br>500 ns Signal Nr. 1<br>Multipath<br>Signal Nr. 2<br>0 A/m<br>0 50 100 150 200 250 300 350<br>Time  t  [ms]<br><!-- End of picture text -->

**Figure 7-6: Time-Varying Multipath Signals**

The degradation limit is defined by the Bit Error Ratio **BERDRP = 2.0 × 10**<sup>**-4**</sup> which shall not be exceeded.

<!-- end of page 73 -->

### **7.5.2.8 Tolerable Centre Frequency Error**

The centre frequency error fcmax of the On-board Equipment is defined as the difference between the nominal centre frequency fc = 13.54750 MHz of the Euroloop signal and the corresponding actual centre frequency fac of the modulated Euroloop signal at the input of the On-board Equipment. The Tolerable Centre Frequency Error (TCFE) is a requirement for the On-board Equipment to receive a wanted Euroloop signal with the maximum allowed centre frequency error fcmax without exceeding a given degradation.

The degradation limit is defined by the maximum allowed **BERTCFE = 2.0 × 10**<sup>**-4**</sup> .

The maximum centre frequency error fcmax shall not exceed **fcmax = fc fc · 30 ppm** .

### **7.5.2.9 Tolerable Chip Rate Error**

The chip rate error of the On-board Equipment is defined as the difference between the nominal chip rate Rc of the Euroloop signal and the corresponding actual chip rate Rac of the modulated Euroloop signal at the input of the On-board Equipment.

The Tolerable Chip Rate Error (TCRE) is a requirement for the On-board Equipment to receive a wanted Euroloop signal with the maximum allowed chip rate error without exceeding a given degradation.

The degradation limit is defined by the maximum allowed **BERTCRE = 2.0 × 10**<sup>**-4**</sup> .

The maximum Chip Rate (CR) error fCRmax shall not exceed **fCRmax = Rc Rc · 70 ppm** .

### **7.5.2.10 Tolerable MTIE of the Chip Rate**

The tolerable MTIE of the chip rate is a requirement for the On-board Equipment to receive a wanted Euroloop signal with an MTIE according to sub-clause 6.7.4 without exceeding a given degradation.

The degradation limit is defined by the maximum allowed **BERTCRE = 2.0 × 10**<sup>**-4**</sup> .

<!-- end of page 74 -->

## **7.6 Power Supply of the On-board Equipment**

The On-board Equipment shall be powered from a power supply of the vehicle. The interface for the power supply is not standardized. The power supply of the vehicle and of the On-board Equipment is assumed to comply with EN 50155 [N18].

## **7.7 Environmental Requirements**

### **7.7.1 On-board Equipment**

The On-board Equipment shall comply with the applicable environmental requirements of EN 50125-1 [N24] and EN 50155 [N18].

### **7.7.2 Environmental Conditions for the Antenna Unit Function**

In case the Eurobalise antenna is used for reception of the Euroloop Up-link signal, the environmental conditions for the Antenna Unit function shall be according to SUBSET-036 [N6].

## **7.8 Installation Constraints for the Antenna Unit Function**

If a common Antenna Unit is used for the Euroloop and Eurobalise system, the installation constraints of the Eurobalise system apply.

The Antenna Unit function shall be installed on the train to allow for

- the reception of the up-link Euroloop signal by the LTM function from Interface „AL1‟, and

- the transmission of the activation signal into the air gap Interface „AL4‟ complying with the requirements specified in sub-clause 7.3.3.

## **7.9 Specific Electrical Requirements**

The On-board Equipment shall comply with the applicable electrical requirements of EN 50155 [N18].

<!-- end of page 75 -->

## **7.10 Test Requirements**

### **7.10.1 General**

This sub-clause lists the test tools required to test the On-board Equipment. The specifications of these test tools are provided in the SUBSET-103 entitled “Test Specification for Euroloop” [N5].

### **7.10.2 Test Signals**

The Test Signals for the On-board Equipment are defined in SUBSET-103 [N5].

### **7.10.3 Test Tools**

### **7.10.3.1 Euroloop Reference Antenna**

For interoperability reasons within the ELS, the Euroloop Reference Antenna (ERA) shall be standardised as a laboratory equivalent for the ELC in trackside environment. The ERA shall allow the transmission of the Euroloop signal and the required interfering test signals specified in subclause 7.10.2 within laboratory environment.

### **7.10.3.2 Magnetic Field Probe**

Measurements of the magnetic field strength shall be performed with the Magnetic Field Probe (MFP) detailed in sub-clause 6.12.3.1.

<!-- end of page 76 -->

## **7.11 EMC Requirements**

### **7.11.1 Emission**

### **7.11.1.1 Aspects Not Related to the Air Gap**

The applicable EMC standard for On-board Equipment (OE) is the EN 50121-3-2 [N2].

The corresponding emission requirements are specified in clause 7 of EN 50121-3-2 [N2].

The On-board Equipment shall comply with the emission requirements stated in Table 7-1.

**Table 7-1: Emission Requirements for On-board Equipment**

|**Topic**|**Standard**|**Reference**|
|---|---|---|
|AC or DC terminals,<br>Signal lines|EN 50121-3-2 [N2]|Table 5|
|Enclosure|EN 50121-3-2 [N2]|Table 6|

### **7.11.1.2 Aspects Related to the Air Gap**

### **7.11.1.2.1 In-band Emission**

The emission from the Euroloop On-board Equipment shall comply with EN 302 609 [N26], and the activation signal frequency mask defined in FFFIS for Eurobalise [N6].

### **7.11.1.2.2 Out-band Emission**

The emission from the Euroloop On-board shall comply with EN 302 609 [N26].

### **7.11.2 Immunity**

### **7.11.2.1 Aspects Not Related to the Air Gap**

Immunity requirements for On-board Equipment (OE) are specified in EN 50121-3-2 [N2].

The On-board Equipment shall comply with the immunity requirements state in Table 7-2.

**Table 7-2: Immunity Requirements for On-board Equipment**

|**Topic**|**Standard**|**Reference**|
|---|---|---|
|Power Ports|EN 50121-3-2 [N2]|Table 7|
|Signal Ports|EN 50121-3-2 [N2]|Table 8|
|Case|EN 50121-3-2 [N2]|Table 9|

This requirement does not apply for the frequency range ±500 kHz centred on the nominal frequency of 27.095 MHz of the activation signal.

<!-- end of page 77 -->

### **7.11.2.2 Aspects Related to the Air Gap**

### **7.11.2.2.1 In-band Susceptibility**

The Euroloop On-board Equipment shall be able to operate compliantly with this Standard, when being exposed to the radiated noise of transient burst nature that is typically present in the air-gap during the normal train operation, due to emission from electrical traction drives, cables, and engines.

Shape of such noise bursts, time duration, and frequency distribution are among the most prominent features affecting the susceptibility characteristics of the On-board Equipment. They are strongly dependent on the type of electrification and of the electrical/electronic devices in actual use.

The noise level in the air-gap zone is generally dependent on the geometry and the position of the possible noise sources (radiating cables, reflecting surfaces, etc.), with respect to the position chosen for the Antenna Unit installation.

No harmonised standards exist to date on this kind of susceptibility issue. Therefore, each supplier of On-board Equipment shall responsibly define suitable models representing worst case susceptibility conditions and modes (with reference to the recalled ones) that may be possible within the range of application cases of his commercial interest. The definition of the noise environment and the suitability of the elaborated models are a matter of shared responsibility between suppliers of On-board Equipment, rolling stock devices, and infrastructure devices. Specific compatibility cases may be needed (to be decided on a case by case basis).

The supplier of the On-board Equipment shall then coherently prove the fulfilment of the functionality and the availability requirements for the On-board Equipment, as defined in this Norm, by adequate simulation of such worst case susceptibility conditions and modes during functional Laboratory Tests.

### **7.11.2.2.2 Out-band Susceptibility**

Radiated immunity requirements shall comply with the applicable items of Table 9 in clause 8 of EN 50 121-3-2 [N2]. This requirement does not apply

- for the frequency range 27.095 MHz ± 500 kHz centred on the carrier frequency of the activation signal.

- for the frequency range between DC and 36 MHz of Euroloop up-link signal.

<!-- end of page 78 -->
