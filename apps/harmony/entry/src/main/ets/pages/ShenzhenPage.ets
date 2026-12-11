import { ShenzhenSceneView } from '../view/ShenzhenSceneView';
import { TopBar } from '../view/TopBar';

@Entry
@Component
struct ShenzhenPage {
  build() {
    Stack({ alignContent: Alignment.Top }) {
      ShenzhenSceneView()
        .width('100%')
        .height('100%')

      Column() {
        TopBar({
          title: '深圳湾三维',
          showBack: true,
          showBackgroundToggle: false,
          showMapTools: false
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }
}
