// TEST ONLY. No Steam protocol, ticket, game, save or adapter initialization.
using System;
using System.Diagnostics;
using System.IO;
using System.Threading;
public class FixtureSteam {
 public static void Main(string[] args) {
  string root=AppDomain.CurrentDomain.BaseDirectory;
  File.AppendAllText(Path.Combine(root,"steam-launches.txt"),String.Join(" ",args)+Environment.NewLine);
  Process.Start(new ProcessStartInfo(Path.Combine(root,"steamapps","common","MoonSweepers","MoonSweepers.exe")){UseShellExecute=false});
 }
}
