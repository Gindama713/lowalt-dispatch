import { router } from '@kit.ArkUI';
import { SettingsStore } from '../client/SettingsStore';
import {
  brandPrimary,
  inkPrimary,
  inkSecondary,
  inkTertiary,
  radiusButton,
  surfaceCard,
  surfaceTopBar,
  touchMin,
  typeBody,
  typeCaption,
  typeTitle
} from '../theme/DesignTokens';
import { Banner } from './Banner';

@Component
export struct TopBar {
  @Prop title: string = '';
  @Prop showBack: boolean = true;
  @Prop showBackgroundToggle: boolean = true;
  @Prop showMapTools: boolean = false;
  @Prop mapStyle: string = 'street';
  @Prop satelliteEnabled: boolean = true;
  @StorageLink('bg3dEnabled') bg3dEnabled: boolean = true;

  build() {
    Column() {
      Banner()
      Row() {
        if (this.showBack) {
          Text('返回')
            .fontSize(typeBody)
            .fontColor(brandPrimary)
            .height(touchMin)
            .constraintSize({ minWidth: touchMin })
            .textAlign(TextAlign.Center)
            .onClick(() => {
              router.back();
            })
        }
        Text(this.title)
          .fontSize(typeTitle)
          .fontWeight(FontWeight.Medium)
          .fontColor(inkPrimary)
          .margin({ left: this.showBack ? 8 : 0 })
          .maxLines(1)
          .layoutWeight(1)
        if (this.showMapTools) {
          this.mapTools()
        } else if (this.showBackgroundToggle) {
          Text(this.bg3dEnabled ? '3D背景：开' : '3D背景：关')
            .fontSize(typeCaption)
            .fontColor(this.bg3dEnabled ? brandPrimary : inkSecondary)
            .backgroundColor(this.bg3dEnabled ? '#D9E6F7F1' : '#D9E9EEEC')
            .borderRadius(radiusButton)
            .padding({ left: 10, right: 10 })
            .height(touchMin)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              SettingsStore.setBg3dEnabled(!this.bg3dEnabled);
            })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 0, bottom: 0 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .backgroundColor(surfaceTopBar)
    .border({ width: { bottom: 1 }, color: '#33FFFFFF' })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  mapTools() {
    Row() {
      Row() {
        Text('街道')
          .fontSize(typeCaption)
          .fontColor(this.mapStyle === 'street' ? '#FFFFFF' : inkSecondary)
          .backgroundColor(this.mapStyle === 'street' ? brandPrimary : surfaceCard)
          .borderRadius(radiusButton)
          .padding({ left: 10, right: 10 })
          .height(32)
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.emitChrome('street');
          })
        Text('卫星')
          .fontSize(typeCaption)
          .fontColor(!this.satelliteEnabled ? inkTertiary : this.mapStyle === 'satellite' ? '#FFFFFF' : inkSecondary)
          .backgroundColor(this.mapStyle === 'satellite' && this.satelliteEnabled ? brandPrimary : surfaceCard)
          .borderRadius(radiusButton)
          .padding({ left: 10, right: 10 })
          .height(32)
          .margin({ left: 4 })
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.emitChrome('satellite');
          })
      }
      .height(touchMin)
      .alignItems(VerticalAlign.Center)
      .margin({ right: 8 })

      Text('ENU示意')
        .fontSize(typeCaption)
        .fontColor(brandPrimary)
        .height(touchMin)
        .constraintSize({ minWidth: touchMin })
        .textAlign(TextAlign.Center)
        .onClick(() => {
          this.emitChrome('enu');
        })
    }
    .alignItems(VerticalAlign.Center)
  }

  private emitChrome(cmd: string): void {
    AppStorage.setOrCreate('mapChromeCmd', cmd);
    const current = AppStorage.get('mapChromeSerial') as number;
    const next = typeof current === 'number' ? current + 1 : 1;
    AppStorage.setOrCreate('mapChromeSerial', next);
  }
}
