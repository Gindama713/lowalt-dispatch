import { router } from '@kit.ArkUI';
import { AlertStore } from '../client/AlertStore';
import { describeDefaultNetwork } from '../client/NetworkLabel';
import { Repository } from '../client/Repository';
import { SettingsStore } from '../client/SettingsStore';
import { Health } from '../model/types';
import { Drone3DBackground } from '../view/Drone3DBackground';

@Entry
@Component
struct Index {
  @StorageLink('sourceMode') sourceMode: string = 'mock';
  @StorageLink('apiBase') apiBase: string = '';
  @StorageLink('bg3dEnabled') bg3dEnabled: boolean = true;
  @StorageLink('alertCount') alertCount: number = 0;
  @State healthText: string = '检查中';
  @State networkText: string = '读取中';
  @State statusNote: string = '';
  @State refreshing: boolean = false;
  @State infoVisible: boolean = false;
  @State infoTitle: string = '';
  @State infoText: string = '';
  private healthTimer: number = -1;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.reloadStatus();
    this.healthTimer = setInterval(() => {
      this.reloadStatus();
    }, 10000);
  }

  aboutToDisappear(): void {
    if (this.healthTimer >= 0) {
      clearInterval(this.healthTimer);
      this.healthTimer = -1;
    }
  }

  onPageShow(): void {
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private reloadStatus(): void {
    Repository.get().getHealth().then((health: Health) => {
      if (health.status === 'ok') {
        this.healthText = this.sourceMode === 'mock' ? '本地正常' : '已连接';
      } else if (health.status === 'degraded') {
        this.healthText = '服务降级';
        AlertStore.add('health_degraded', '服务降级', '首页 /health 为 degraded。' + health.storage_note, '首页状态');
      } else {
        this.healthText = health.status;
      }
      this.statusNote = '';
      this.refreshing = false;
    }).catch((err: Object) => {
      this.healthText = '连接失败';
      this.statusNote = AlertStore.recordFromError('首页状态', err);
      this.refreshing = false;
    });
    describeDefaultNetwork().then((label: string) => {
      this.networkText = label;
    });
  }

  private showInfo(title: string, text: string): void {
    this.infoTitle = title;
    this.infoText = text;
    this.infoVisible = true;
  }

  private handleChip(kind: string): void {
    if (kind === 'connection') {
      const mockNote = this.sourceMode === 'mock' ? '当前是 Mock 示例，状态来自本地数据，不表示真实服务已连接。' : '';
      this.showInfo('连接状态', '健康检查：' + this.healthText + '\n默认网络：' + this.networkText + '\n' + mockNote);
      return;
    }
    if (kind === 'source') {
      const source = this.sourceMode === 'http' ? '真实接口：' + this.apiBase : 'Mock 示例：读取应用内置数据';
      this.showInfo('数据源', source + '\n可在已有设置页切换数据源与一期 API 地址。');
      return;
    }
    if (kind === 'simulation') {
      this.showInfo('仿真数据', '场景、航线和示例任务都是仿真或构造数据，不是实测飞行。本应用不下发飞控指令。');
      return;
    }
    if (kind === 'dispatch') {
      this.showInfo('自动派飞：关闭', '此状态只读，不可打开。本期不提供开启入口，也不会下发派飞或飞控指令。');
      return;
    }
    if (kind === 'background') {
      SettingsStore.setBg3dEnabled(!this.bg3dEnabled);
    }
  }

  private handleEntry(entryKey: string): void {
    if (entryKey === 'tasks') {
      router.pushUrl({ url: 'pages/TaskListPage' });
      return;
    }
    if (entryKey === 'create') {
      router.pushUrl({ url: 'pages/TaskCreatePage' });
      return;
    }
    if (entryKey === 'map') {
      router.pushUrl({ url: 'pages/MapPage' });
      return;
    }
    if (entryKey === 'alerts') {
      router.pushUrl({ url: 'pages/AlertsPage' });
      return;
    }
    if (entryKey === 'settings') {
      router.pushUrl({ url: 'pages/SettingsPage' });
      return;
    }
    if (entryKey === 'agent') {
      router.pushUrl({ url: 'pages/AgentPage' });
      return;
    }
    if (entryKey === 'intakes') {
      router.pushUrl({ url: 'pages/AgentPage' });
      return;
    }
    if (entryKey === 'environment') {
      this.showInfo('环境状态 · 不可用', '第 4 期再提供只读环境摘要。本期没有环境页面或接口请求，也不搬天气、风场 WebGL。');
      return;
    }
    if (entryKey === 'geo') {
      this.showInfo('地理规划 · 不可用', '后续新页先提供真实地点的路线摘要和冲突列表。地理底图待授权与组件选型后接入，瓦片仍在线加载，不制作本地地图包；检查失败显示「未知」，不放行。');
      return;
    }
    if (entryKey === 'flysafe') {
      this.showInfo('厂商围栏参考 · 不可用',
        '后续新页提供大疆 FlySafe 厂商地理围栏参考，不是 UOM，也不是飞行批准。全国红区将作为地理规划页里的开关，颜色为 #d64545；查询失败显示「未知」，不放行。点击红区查看备注目前控制台也还没落地，不宣称已有。');
      return;
    }
    if (entryKey === 'cr30') {
      this.showInfo('CR30 巡展 · 演示', '当前首页与已有页面使用 rawfile/drone3d/ 中的离线 CR30 模型，展示旋转和零件循环拆解／复原动画。这是本机演示背景，不是实飞；本期没有新增巡展页面。');
      return;
    }
    if (entryKey === 'shenzhen') {
      router.pushUrl({ url: 'pages/ShenzhenPage' });
    }
  }

  @Builder
  statusChip(text: string, kind: string) {
    Text(text)
      .height(32)
      .maxLines(1)
      .fontSize(12)
      .fontColor(kind === 'dispatch' ? '#7A4E00' : kind === 'simulation' ? '#7A2E0E' : kind === 'background' ? '#0B6E4F' : '#31433D')
      .backgroundColor(kind === 'dispatch' ? '#FFF4D6' : kind === 'simulation' ? '#FDE7D9' : kind === 'background' ? '#E6F7F0' : '#E6FFFFFF')
      .borderRadius(16)
      .padding({ left: 12, right: 12 })
      .onClick(() => {
        this.handleChip(kind);
      })
  }

  @Builder
  sectionTitle(title: string, subtitle: string) {
    Row() {
      Text(title)
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor('#10231E')
      Blank()
      Text(subtitle)
        .fontSize(11)
        .fontColor('#52655E')
    }
    .width('100%')
    .margin({ top: 18, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  capsule(title: string, subtitle: string, badge: string, entryKey: string, tone: string) {
    Column() {
      Row() {
        Text(title)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#10231E')
        Text(badge)
          .maxLines(1)
          .fontSize(11)
          .fontColor(tone === 'reference' ? '#B42318' : tone === 'unavailable' ? '#7A4E00' :
            tone === 'demo' ? '#355C7D' : '#0B6E4F')
          .backgroundColor(tone === 'reference' ? '#FDECEC' : tone === 'unavailable' ? '#FFF4D6' :
            tone === 'demo' ? '#E6F0F6' : '#E6F7F0')
          .borderRadius(8)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .margin({ left: 4 })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(subtitle)
        .width('100%')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontSize(11)
        .fontColor('#52655E')
        .margin({ top: 5 })
    }
    .layoutWeight(1)
    .height(72)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16 })
    .backgroundColor('#E6FFFFFF')
    .border({ width: 1, color: tone === 'reference' ? '#66D64545' : '#66FFFFFF' })
    .borderRadius(16)
    .onClick(() => {
      this.handleEntry(entryKey);
    })
  }

  build() {
    Stack() {
      Drone3DBackground({ scrimColor: '#5207121C' })
      Column() {
        Column() {
          Row() {
            Column() {
              Text('AERIS')
                .fontSize(30)
                .fontWeight(FontWeight.Bold)
                .fontColor('#F2FAF7')
              Text('低空任务调度')
                .fontSize(14)
                .fontColor('#D9ECF5')
                .margin({ top: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            Blank()
            Text('一期 · 鸿蒙')
              .fontSize(11)
              .fontColor('#D9ECF5')
              .backgroundColor('#33000000')
              .borderRadius(12)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Column() {
            Row() {
              Text('运行状态')
                .fontSize(18)
                .fontWeight(FontWeight.Medium)
                .fontColor('#10231E')
              Blank()
              Text(this.healthText)
                .fontSize(13)
                .fontColor('#0B6E4F')
            }
            .width('100%')
            Text(this.networkText + ' · ' + (this.sourceMode === 'http' ? '真实接口' : 'Mock 示例'))
              .width('100%')
              .fontSize(12)
              .fontColor('#52655E')
              .margin({ top: 6 })
            if (this.statusNote.length > 0) {
              Text(this.statusNote)
                .width('100%')
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontSize(11)
                .fontColor('#52655E')
                .margin({ top: 5 })
            }
          }
          .width('100%')
          .padding(14)
          .margin({ top: 18 })
          .backgroundColor('#D9FFFFFF')
          .border({ width: 1, color: '#66FFFFFF' })
          .borderRadius(16)
          .alignItems(HorizontalAlign.Start)

          Scroll() {
            Row({ space: 8 }) {
              this.statusChip('连接：' + this.healthText, 'connection')
              this.statusChip('数据源：' + (this.sourceMode === 'http' ? '真实接口' : 'Mock 示例'), 'source')
              this.statusChip('仿真数据', 'simulation')
              this.statusChip('自动派飞：关闭', 'dispatch')
              this.statusChip(this.bg3dEnabled ? '3D 背景：开' : '3D 背景：关', 'background')
            }
            .height(32)
            .padding({ right: 16 })
          }
          .width('100%')
          .height(32)
          .margin({ top: 14 })
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.Start)

          Text('仿真或构造数据 · 非实测飞行 · 不下发飞控指令')
            .width('100%')
            .fontSize(11)
            .fontColor('#D9ECF5')
            .margin({ top: 10 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 22, bottom: 14 })

        Refresh({ refreshing: $$this.refreshing }) {
          Scroll(this.scroller) {
            Column() {
              this.sectionTitle('功能', '任务与本机状态')
              Row({ space: 12 }) {
                this.capsule('任务列表', '已有任务与状态', '进入', 'tasks', 'normal')
                this.capsule('新建任务', '创建 ENU 米制任务', '进入', 'create', 'normal')
              }
              .width('100%')
              Row({ space: 12 }) {
                this.capsule('调度助手', '多轮工具 · 任务工单', '进入', 'agent', 'normal')
                this.capsule('环境状态', '后续提供只读摘要', '不可用', 'environment', 'unavailable')
              }
              .width('100%')
              .margin({ top: 12 })
              Row({ space: 12 }) {
                this.capsule('告警', '本机列表 · ' + String(this.alertCount) + ' 条', '查看', 'alerts', 'normal')
                this.capsule('设置', '数据源与背景设置', '进入', 'settings', 'normal')
              }
              .width('100%')
              .margin({ top: 12 })

              this.sectionTitle('规划', '已有 ENU 与后续能力')
              Row({ space: 12 }) {
                this.capsule('场景地图', '街道 / 卫星底图 · 仿真叠层', '进入', 'map', 'normal')
                this.capsule('地理规划', '路线摘要与冲突列表', '不可用', 'geo', 'unavailable')
              }
              .width('100%')
              Row({ space: 12 }) {
                this.capsule('厂商围栏参考', 'FlySafe · 非批准', '不可用', 'flysafe', 'reference')
                Column()
                  .layoutWeight(1)
                  .height(72)
              }
              .width('100%')
              .margin({ top: 12 })

              this.sectionTitle('演示', '明确标注，不冒充实飞')
              Row({ space: 12 }) {
                this.capsule('CR30 巡展', '离线模型与拆解动画', '演示', 'cr30', 'demo')
                this.capsule('深圳湾三维', '程序生成艺术场景', '演示', 'shenzhen', 'demo')
              }
              .width('100%')

              Text('第 1 期仅重构首页信息架构。不可用与演示入口只展示说明，不新增后端能力。')
                .width('100%')
                .fontSize(11)
                .fontColor('#52655E')
                .textAlign(TextAlign.Center)
                .margin({ top: 20, bottom: 24 })
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 16 })
          }
          .width('100%')
          .height('100%')
          .scrollBar(BarState.Auto)
        }
        .layoutWeight(1)
        .onRefreshing(() => {
          this.refreshing = true;
          this.reloadStatus();
        })
      }
      .width('100%')
      .height('100%')

      if (this.infoVisible) {
        Stack({ alignContent: Alignment.Center }) {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#66000000')
            .onClick(() => {
              this.infoVisible = false;
            })
          Column() {
            Text(this.infoTitle)
              .width('100%')
              .fontSize(19)
              .fontWeight(FontWeight.Medium)
              .fontColor('#10231E')
            Text(this.infoText)
              .width('100%')
              .fontSize(14)
              .lineHeight(22)
              .fontColor('#3D4A45')
              .margin({ top: 14 })
            Button('知道了')
              .width('100%')
              .height(44)
              .margin({ top: 20 })
              .backgroundColor('#0B6E4F')
              .onClick(() => {
                this.infoVisible = false;
              })
          }
          .width('86%')
          .padding(20)
          .backgroundColor('#FFFFFFFF')
          .borderRadius(20)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}
