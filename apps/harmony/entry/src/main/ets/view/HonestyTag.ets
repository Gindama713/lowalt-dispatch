import {
  demoBg,
  demoText,
  referenceBg,
  referenceText,
  simulationBg,
  simulationText,
  typeCaption,
  warningBg,
  warningText
} from '../theme/DesignTokens';

@Component
export struct HonestyTag {
  @Prop text: string = '';
  /** mock | live | simulation | rehearsal | demo | reference | unavailable */
  @Prop kind: string = 'demo';

  build() {
    Text(this.text)
      .fontSize(typeCaption)
      .fontColor(this.fg())
      .backgroundColor(this.bg())
      .borderRadius(4)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
  }

  private fg(): string {
    if (this.kind === 'simulation' || this.kind === 'rehearsal') {
      return this.kind === 'simulation' ? simulationText : warningText;
    }
    if (this.kind === 'mock' || this.kind === 'unavailable') {
      return warningText;
    }
    if (this.kind === 'reference') {
      return referenceText;
    }
    if (this.kind === 'live') {
      return '#0B4F6E';
    }
    return demoText;
  }

  private bg(): string {
    if (this.kind === 'simulation') {
      return simulationBg;
    }
    if (this.kind === 'mock' || this.kind === 'unavailable' || this.kind === 'rehearsal') {
      return warningBg;
    }
    if (this.kind === 'reference') {
      return referenceBg;
    }
    if (this.kind === 'live') {
      return '#E6F4FA';
    }
    return demoBg;
  }
}
