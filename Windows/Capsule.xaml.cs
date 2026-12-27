using Microsoft.Win32;
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace StarDash
{
    public partial class Capsule : Window
    {
        private const string SettingsKey = @"HKEY_CURRENT_USER\Software\StarDreamTech\StarDash";
        private const double MiniWidth = 226, MiniHeight = 48;
        private readonly bool testing;
        private readonly Sampler sampler = new Sampler();
        private readonly List<Sample> history = new List<Sample>();
        private readonly DispatcherTimer metrics = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) };
        private readonly DispatcherTimer hover = new DispatcherTimer();
        private readonly ContextMenu menu = new ContextMenu();
        private Forms.NotifyIcon tray;
        private Sample current = new Sample();
        private bool expanded, pinned, compact, dark;
        private string theme;

        [STAThread]
        public static int Main(string[] args)
        {
            bool test = args.Contains("--self-test");
            using (var guard = new Mutex(true, test ? null : @"Local\StarDreamTech.StarDash", out bool first))
            {
                if (!first && !test) return 0;
                try
                {
                    var app = new Application();
                    var capsule = new Capsule(test);
                    if (test) return capsule.SmokeTest();
                    return app.Run(capsule);
                }
                catch (Exception ex)
                {
                    if (test) File.WriteAllText("test.log", ex.ToString());
                    else MessageBox.Show(ex.Message, "星盘");
                    return 1;
                }
            }
        }

        private Capsule(bool test)
        {
            testing = test;
            InitializeComponent();
            var icon = new IconBitmapDecoder(new Uri("pack://application:,,,/StarDash.ico"),
                                             BitmapCreateOptions.None, BitmapCacheOption.OnLoad);
            Logo.Source = icon.Frames.OrderByDescending(frame => frame.PixelWidth).First();
            theme = test ? "system" : Registry.GetValue(SettingsKey, "Theme", "system") as string;
            if (theme != "dark" && theme != "light") theme = "system";
            compact = !test && Equals(Registry.GetValue(SettingsKey, "Compact", 0), 1);
            ApplyTheme();
            Auto.Click += (s,e) => ChangeTheme("system");
            Light.Click += (s,e) => ChangeTheme("light");
            Dark.Click += (s,e) => ChangeTheme("dark");
            Compact.Click += (s,e) => { compact = !compact; Save(); LayoutPanel(); };
            Pin.Click += (s,e) => TogglePin();
            Header.MouseLeftButtonUp += (s,e) => { if (!e.Handled) TogglePin(); };
            Mini.MouseLeftButtonUp += (s,e) => TogglePin();
            More.Click += (s,e) => OpenMenu();
            MouseRightButtonUp += (s,e) => OpenMenu();
            menu.Closed += (s,e) => ScheduleHover();
            AddAction("跟随系统", () => ChangeTheme("system"));
            AddAction("浅色", () => ChangeTheme("light"));
            AddAction("深色", () => ChangeTheme("dark"));
            menu.Items.Add(new Separator());
            AddAction("固定 / 取消固定", TogglePin);
            AddAction("退出星盘", Close);
            KeyDown += (s,e) => { if (e.Key == Key.Escape) { pinned = false; ShowDetails(false); } };
            hover.Tick += (s,e) =>
            {
                hover.Stop();
                if (!pinned && !menu.IsOpen) ShowDetails(IsMouseOver);
            };
            MouseEnter += (s,e) => ScheduleHover();
            MouseLeave += (s,e) => ScheduleHover();
            metrics.Tick += (s,e) => Refresh();
            Loaded += (s,e) =>
            {
                if (testing) return;
                tray = new Forms.NotifyIcon
                {
                    Icon = System.Drawing.Icon.ExtractAssociatedIcon(Process.GetCurrentProcess().MainModule.FileName),
                    Text = "星盘 StarDash", Visible = true
                };
                tray.MouseClick += (sender,click) => Dispatcher.BeginInvoke(new Action(() =>
                {
                    if (click.Button == Forms.MouseButtons.Right) OpenMenu();
                    else TogglePin();
                }));
                SystemEvents.DisplaySettingsChanged += DisplayChanged;
                Refresh();
                metrics.Start();
            };
            Closed += (s,e) =>
            {
                metrics.Stop();
                hover.Stop();
                SystemEvents.DisplaySettingsChanged -= DisplayChanged;
                tray?.Dispose();
            };
            LayoutPanel();
        }

        private void DisplayChanged(object sender, EventArgs e) => Dispatcher.BeginInvoke(new Action(LayoutPanel));
        private void AddAction(string label, Action action)
        {
            var item = new MenuItem { Header = label };
            item.Click += (s,e) => action();
            menu.Items.Add(item);
        }

        private void OpenMenu()
        {
            hover.Stop();
            menu.PlacementTarget = this;
            menu.Placement = System.Windows.Controls.Primitives.PlacementMode.MousePoint;
            menu.IsOpen = true;
        }

        private void ScheduleHover()
        {
            hover.Stop();
            if (pinned || menu.IsOpen || IsMouseOver == expanded) return;
            hover.Interval = TimeSpan.FromMilliseconds(IsMouseOver ? 80 : 320);
            hover.Start();
        }

        private void TogglePin()
        {
            pinned = !pinned;
            hover.Stop();
            ShowDetails(pinned || IsMouseOver);
            LayoutPanel();
        }

        private void ShowDetails(bool value)
        {
            if (expanded == value) return;
            expanded = value;
            LayoutPanel();
            if (!testing && SystemParameters.ClientAreaAnimation)
            {
                var view = expanded ? (FrameworkElement)Details : Mini;
                view.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 1, TimeSpan.FromMilliseconds(165)));
            }
        }

        private void LayoutPanel()
        {
            var area = SystemParameters.WorkArea;
            Mini.Visibility = expanded ? Visibility.Collapsed : Visibility.Visible;
            Details.Visibility = expanded ? Visibility.Visible : Visibility.Collapsed;
            UpDuration.Visibility = DownDuration.Visibility =
                UpGraph.Visibility = DownGraph.Visibility = compact ? Visibility.Collapsed : Visibility.Visible;
            Pin.Content = pinned ? "取消固定" : "固定";
            Pin.Background = pinned ? Brush("Track") : Brushes.Transparent;
            Compact.Content = compact ? "展开" : "精简";
            Width = Math.Min(expanded ? 380 : MiniWidth, area.Width);
            // WPF queues the invalidation of ancestors when a nested graph is hidden.
            // Flush the layout pass before reading the height for a borderless window.
            Body.UpdateLayout();
            Body.InvalidateMeasure();
            Body.Measure(new Size(Width - 2, double.PositiveInfinity));
            Height = Math.Min(expanded ? Math.Ceiling(Body.DesiredSize.Height) + 2 : MiniHeight, area.Height - 12);
            Left = Math.Round(area.Left + (area.Width - Width) / 2);
            Top = area.Top + 6;
            UpdateLayout();
            Draw();
        }

        private void Save()
        {
            if (testing) return;
            try
            {
                Registry.SetValue(SettingsKey, "Theme", theme);
                Registry.SetValue(SettingsKey, "Compact", compact ? 1 : 0);
            }
            catch (UnauthorizedAccessException) { /* the session can still change appearance */ }
        }

        private void ChangeTheme(string mode)
        {
            theme = mode;
            Save();
            ApplyTheme();
            Draw();
        }

        private bool IsDark()
        {
            if (theme != "system") return theme == "dark";
            return Equals(Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                                            "AppsUseLightTheme", 1), 0);
        }

        private SolidColorBrush Brush(string key) => (SolidColorBrush)Resources[key];
        private void Paint(string key, string hex)
        {
            var color = (Color)ColorConverter.ConvertFromString("#" + hex);
            var brush = new SolidColorBrush(color);
            brush.Freeze();
            Resources[key] = brush;
        }

        private void ApplyTheme()
        {
            dark = IsDark();
            Paint("Paper", dark ? "10131D" : "F3F6FC");
            Paint("Card", dark ? "1B202E" : "FFFFFF");
            Paint("Ink", dark ? "F3F6FF" : "182438");
            Paint("Muted", dark ? "A9B3C8" : "56657B");
            Paint("Track", dark ? "303849" : "E1E7F1");
            Paint("Edge", dark ? "303749" : "D8E0EE");
            Paint("Cpu", dark ? "59C2FF" : "166AD8");
            Paint("Ram", dark ? "B099FF" : "7948D3");
            Paint("Disk", dark ? "FFB966" : "C26B13");
            Paint("Down", dark ? "45DDB5" : "007F68");
            Paint("Up", dark ? "A0A6FF" : "5359C6");
            Auto.Background = theme == "system" ? Brush("Card") : Brushes.Transparent;
            Dark.Background = theme == "dark" ? Brush("Card") : Brushes.Transparent;
            Light.Background = theme == "light" ? Brush("Card") : Brushes.Transparent;
            Pin.Background = pinned ? Brush("Track") : Brushes.Transparent;
            menu.Foreground = Brush("Ink");
            menu.Background = Brush("Card");
        }

        private void Refresh()
        {
            var s = sampler.Read();
            if (double.IsNaN(s.Down) || s.At - current.At > 6) history.Clear();
            else history.Add(s);
            current = s;
            history.RemoveAll(p => s.At - p.At > 60);
            if (theme == "system" && dark != IsDark()) ApplyTheme();
            var power = Forms.SystemInformation.PowerStatus;
            var status = power.BatteryChargeStatus;
            Battery.Text = status == Forms.BatteryChargeStatus.Unknown ||
                           (status & Forms.BatteryChargeStatus.NoSystemBattery) != 0 ? "" :
                (power.PowerLineStatus == Forms.PowerLineStatus.Online ? "已接电   " : "电池   ") +
                Percent(power.BatteryLifePercent);
            Draw();
        }

        private static string Percent(double n) => double.IsNaN(n) ? "—" : (n * 100).ToString("0") + "%";
        private void Draw()
        {
            CpuPct.Text = DialText.Text = Percent(current.Cpu);
            DiskPct.Text = StoragePct.Text = Percent(current.Disk);
            RamPct.Text = Percent(current.Ram);
            RamText.Text = current.RamText;
            DiskText.Text = current.DiskText; DiskText.ToolTip = current.DiskText;
            DownRate.Text = Sample.Rate(current.Down, true);
            UpRate.Text = Sample.Rate(current.Up, true);
            Download.Text = Sample.Rate(current.Down);
            Upload.Text = Sample.Rate(current.Up);
            if (!expanded)
            {
                Bar(CpuBar, current.Cpu, "Cpu");
                Bar(DiskBar, current.Disk, "Disk");
                Chart(MiniDown, true, 20);
                Chart(MiniUp, false, 20);
                return;
            }
            Bar(RamBar, current.Ram, "Ram");
            Bar(StorageBar, current.Disk, "Disk");
            Dial.Children.Clear();
            Arc(1, Brush("Track"));
            if (current.Cpu > 0) Arc(current.Cpu, new LinearGradientBrush(Brush("Cpu").Color, Brush("Up").Color, 0));
            if (!compact) { Chart(DownGraph, true, 60); Chart(UpGraph, false, 60); }
        }

        private void Bar(Canvas canvas, double n, string key)
        {
            canvas.Children.Clear();
            Action<double, string> draw = (amount, name) => canvas.Children.Add(new Rectangle
            {
                Width = amount * canvas.ActualWidth, Height = 5, RadiusX = 2.5, RadiusY = 2.5, Fill = Brush(name)
            });
            draw(1, "Track");
            if (n > 0) draw(Math.Min(n, 1), key);
        }

        private void Arc(double fraction, Brush brush)
        {
            Func<double, Point> point = angle => new Point(56 + 51 * Math.Cos(angle), 56 + 51 * Math.Sin(angle));
            double start = Math.PI * 0.74, sweep = Math.PI * 1.52 * fraction;
            var arc = new ArcSegment(point(start + sweep), new Size(51, 51), 0, sweep > Math.PI, SweepDirection.Clockwise, true);
            var line = new PathFigure(point(start), new[] { arc }, false);
            Dial.Children.Add(new System.Windows.Shapes.Path
            {
                Data = new PathGeometry(new[] { line }), Stroke = brush, StrokeThickness = 8,
                StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round
            });
        }

        private void Chart(Canvas canvas, bool down, int seconds)
        {
            canvas.Children.Clear();
            if (seconds == 60)
            {
                foreach (var y in new[] { canvas.Height / 2, canvas.Height - 1.5 })
                    canvas.Children.Add(new Line { X1 = 0, X2 = canvas.ActualWidth, Y1 = y, Y2 = y,
                        Stroke = Brush("Edge"), StrokeDashArray = new DoubleCollection { 2, 3 } });
            }
            var samples = history.Where(s => current.At - s.At <= seconds).ToArray();
            if (samples.Length == 0 || canvas.ActualWidth < 4) return;
            var ink = Brush(down ? "Down" : "Up");
            Func<Sample,double> rate = s => down ? s.Down : s.Up;
            double peak = Math.Max(1, samples.Max(rate)), h = canvas.Height - 3;
            var line = new Polyline { Stroke = ink, StrokeThickness = seconds == 20 ? 1.25 : 1.75, StrokeLineJoin = PenLineJoin.Round };
            foreach (var s in samples)
                line.Points.Add(new Point(1.5 + (canvas.ActualWidth - 3) * (1 - (current.At - s.At) / seconds),
                                         1.5 + h * (1 - rate(s) / peak)));
            var last = line.Points.Last();
            var fill = new Polygon { Points = line.Points.Clone(),
                Fill = new LinearGradientBrush(ink.Color, Colors.Transparent, 90), Opacity = .25 };
            fill.Points.Add(new Point(last.X, h + 2));
            fill.Points.Add(new Point(line.Points[0].X, h + 2));
            canvas.Children.Add(fill);
            canvas.Children.Add(line);
            var dot = new Ellipse { Width = 3, Height = 3, Fill = ink };
            Canvas.SetLeft(dot, last.X - 1.5);
            Canvas.SetTop(dot, last.Y - 1.5);
            canvas.Children.Add(dot);
        }

        private void Snapshot(string file)
        {
            UpdateLayout();
            Draw();
            UpdateLayout();
            var image = new RenderTargetBitmap((int)Width * 2, (int)Height * 2, 192, 192, PixelFormats.Pbgra32);
            image.Render(Surface);
            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(image));
            using (var stream = File.Create(file)) encoder.Save(stream);
        }

        private int SmokeTest()
        {
            Show();
            Refresh();
            for (int i = 0; i < 5; ++i) { Thread.Sleep(1600); Refresh(); }
            if (double.IsNaN(current.Cpu) || double.IsNaN(current.Disk) || double.IsNaN(current.Ram))
                throw new InvalidOperationException("Windows counters unavailable");
            if (!Sample.Rate(1500000).EndsWith(" MB/s")) throw new InvalidOperationException("Rate units");
            ChangeTheme("dark");
            Snapshot("mini.png");
            ChangeTheme("light");
            Snapshot("mini-light.png");
            ChangeTheme("dark");
            TogglePin();
            if (!expanded || !pinned || Height < 300 || Width != 380) throw new InvalidOperationException("Expand or pin failed");
            Snapshot("dark.png");
            ChangeTheme("light");
            if (dark) throw new InvalidOperationException("Theme failed");
            Snapshot("light.png");
            double normalHeight = Height;
            compact = true;
            LayoutPanel();
            Snapshot("compact.png");
            if (Height >= normalHeight)
                throw new InvalidOperationException($"Compact size {Height}, full {normalHeight}, desired {Body.DesiredSize}");
            ChangeTheme("system");
            if (dark != IsDark()) throw new InvalidOperationException("Follow system");
            pinned = false;
            ShowDetails(false);
            if (Height != MiniHeight || Width != MiniWidth) throw new InvalidOperationException("Collapse failed");
            File.WriteAllText("test.log", "PASS: Windows system metrics, top capsule, pin, expansion, dark/light themes and collapse");
            Close();
            return 0;
        }
    }
}
