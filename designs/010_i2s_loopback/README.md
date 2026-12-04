# 010_i2s_loopback

Digilent Pmod I2S2のAudio OutとAudio Inをステレオケーブルで直結して、DACとADCの往復経路を自己診断します。FPGAが左右に順番にテスト音を出し、戻った信号からPASS/FAILを判定します。

## 接続

電源を切り、I2S2のJP1を **Slave** にしてから、Dockの **J6** に接続します。Master側ではADCもBCLKとLRCKを出力するため、FPGAの出力と競合します。直挿しや延長ケーブルでは、下表のとおり両端の電源・GNDと信号列を合わせます。Dockの端子番号はSipeed回路図のJ6、I2S2の端子番号はDigilent回路図のJ1に従います。

| I2S2端子 | 信号 | Dock J6端子 | FPGAピン |
| --- | --- | --- | --- |
| 1 | DAC MCLK | 11 | F5 |
| 2 | DAC LRCK | 9 | G7 |
| 3 | DAC SCLK (BCLK) | 7 | H8 |
| 4 | DAC SDIN | 5 | H5 |
| 5 | GND | 3 | |
| 6 | 3.3 V | 1 | |
| 7 | ADC MCLK | 12 | G5 |
| 8 | ADC LRCK | 10 | G8 |
| 9 | ADC SCLK (BCLK) | 8 | H7 |
| 10 | ADC SDOUT | 6 | J5 |
| 11 | GND | 4 | |
| 12 | 3.3 V | 2 | |

緑のAudio Outと青のAudio Inを、両端が3.5 mmステレオTRSプラグのケーブル1本でつなぎます。[Dock回路図](https://dl.sipeed.com/fileList/TANG/Primer_25K/02_Schematic/Tang_Primer_25K_Dock_60033_Schematic.pdf) · [Pmod I2S2回路図](https://digilent.com/reference/_media/reference/pmod/pmodi2s2/pmodi2s2_sch.pdf)

## 実行と確認

ルートディレクトリから順に実行し、最初の失敗で止めます。

```powershell
.\fpga.ps1 doctor
.\fpga.ps1 sim 010_i2s_loopback
.\fpga.ps1 build 010_i2s_loopback
.\fpga.ps1 program 010_i2s_loopback
```

書き込み後、約0.8秒で結果が出ます。ケーブルをつなぎ直したら、DockのS1を押して離すと再診断します。

| READY | DONE | 状態 |
| --- | --- | --- |
| 消灯 | 消灯 | 診断中、またはS1で停止中 |
| 点灯 | 消灯 | PASS |
| 消灯 | 点灯 | FAIL |

左に約763 Hz、右に約1,526 Hzの三角波を順に出します。各チャンネルの測定中に、駆動した側のADCが正負のしきい値を期待どおりの回数通過し、反対側の最大振幅が駆動側の4分の1以下なら合格です。これで、信号の有無、周波数と左右の対応を確認できます。診断後のDAC出力は無音です。

DockのUSB-UART（115200 baud、8N1）にも結果を1行出します。S1で再診断すると結果を再送します。各フィールドは16進数で、`L`は左を駆動したとき、`R`は右を駆動したときの「駆動側の最大振幅 / 反対側の最大振幅 / 正負のしきい値を行き来した回数」です。

```text
TEST 010_i2s_loopback FAIL L=000000/000000/000 R=000000/000000/000
```

シミュレーションはI²Sのクロックとフレーム構造を確認し、ケーブル直結、未接続、左右入れ替え、左右短絡、DC固定、片チャンネル欠落、反対側への漏れをモデル化してLED判定とS1での再診断を検証します。結果は`TEST 010_i2s_loopback ... PASS`または`FAIL`で出します。

Dockの50 MHzを整数分周し、MCLK 12.5 MHz、BCLK 3.125 MHz、LRCK 48.828125 kHzを生成します。I²Sでは左右とも32 BCLKのスロットに24ビットを格納します。MCLK/LRCK比は256、BCLK/LRCK比は64です。[CS5343データシート](https://statics.cirrus.com/pubs/proDatasheet/CS5343-44_F5.pdf) · [CS4344データシート](https://www.cirrus.com/docs/ds/cs4344-45-48-datasheet.pdf)
