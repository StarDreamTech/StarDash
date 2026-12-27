using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;

namespace StarDash
{
    internal sealed class Sample
    {
        public double At, Cpu = double.NaN, Ram = double.NaN, Disk = double.NaN;
        public double Down = double.NaN, Up = double.NaN;
        public string RamText = "—", DiskText = "—";

        public static string Rate(double n, bool small = false)
        {
            if (double.IsNaN(n)) return "—";
            var units = new[] { "B/s", "KB/s", "MB/s", "GB/s" };
            int i = 0;
            while (n >= 1000 && i < 3) { n /= 1000; i++; }
            return n.ToString(i == 0 || (small && n >= 10) ? "0" : "0.0") + " " + units[i];
        }
    }

    internal sealed class Sampler
    {
        [DllImport("kernel32.dll")]
        private static extern bool GetSystemTimes(out ulong idle, out ulong kernel, out ulong user);

        [StructLayout(LayoutKind.Sequential)]
        private struct Memory
        {
            public uint Size, Load;
            public ulong Total, Free, TotalPage, FreePage, TotalVirtual, FreeVirtual, Extended;
        }

        [DllImport("kernel32.dll")]
        private static extern bool GlobalMemoryStatusEx(ref Memory memory);

        private readonly Stopwatch clock = Stopwatch.StartNew();
        private ulong lastIdle, lastTotal;
        private double lastTime, nextDisk, disk = double.NaN;
        private string diskText = "—";
        private Dictionary<string, Tuple<long,long>> previous = new Dictionary<string, Tuple<long,long>>();

        public Sample Read()
        {
            var s = new Sample { At = clock.Elapsed.TotalSeconds };
            if (GetSystemTimes(out var idle, out var kernel, out var user))
            {
                ulong total = kernel + user;
                if (lastTotal != 0 && total > lastTotal && idle >= lastIdle)
                    s.Cpu = Math.Max(0, 1 - (double)(idle - lastIdle) / (total - lastTotal));
                lastTotal = total;
                lastIdle = idle;
            }
            var memory = new Memory { Size = (uint)Marshal.SizeOf(typeof(Memory)) };
            if (GlobalMemoryStatusEx(ref memory) && memory.Total != 0)
            {
                s.Ram = 1 - (double)memory.Free / memory.Total;
                s.RamText = $"{(memory.Total - memory.Free) / 1073741824d:0.0} / {memory.Total / 1073741824d:0.0} GB";
            }
            if (s.At >= nextDisk)
            {
                nextDisk = s.At + 30;
                disk = double.NaN;
                diskText = "—";
                try
                {
                    var drive = new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory));
                    long total = drive.TotalSize, free = drive.AvailableFreeSpace;
                    if (total > 0 && free >= 0 && free <= total)
                    {
                        disk = 1 - (double)free / total;
                        diskText = $"可用 {free / 1e9:0.#} GB · 共 {total / 1e9:0.#} GB";
                    }
                }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
            s.Disk = disk;
            s.DiskText = diskText;
            var next = new Dictionary<string, Tuple<long,long>>();
            double seconds = s.At - lastTime;
            long down = 0, up = 0;
            bool delta = false;
            try
            {
                foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
                {
                    if (nic.OperationalStatus != OperationalStatus.Up ||
                        nic.NetworkInterfaceType == NetworkInterfaceType.Loopback ||
                        nic.NetworkInterfaceType == NetworkInterfaceType.Tunnel) continue;
                    try
                    {
                        var stats = nic.GetIPStatistics();
                        long rx = stats.BytesReceived, tx = stats.BytesSent;
                        next[nic.Id] = Tuple.Create(rx, tx);
                        if (!previous.TryGetValue(nic.Id, out var old) || old.Item1 > rx || old.Item2 > tx) continue;
                        delta = true;
                        down += rx - old.Item1;
                        up += tx - old.Item2;
                    }
                    catch (NetworkInformationException) { }
                }
            }
            catch (NetworkInformationException) { }
            if (delta && seconds > 0 && seconds <= 6)
            {
                s.Down = down / seconds;
                s.Up = up / seconds;
            }
            previous = next;
            lastTime = s.At;
            return s;
        }
    }
}
