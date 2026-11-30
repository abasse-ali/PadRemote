// PadRemoteLock : clavier et souris de PadRemote sur l'écran de verrouillage de Windows.
//
// Windows isole l'écran de verrouillage (bureau « Winlogon ») : une application ordinaire
// ne peut pas y envoyer de touches. Ce service (compte Système) lance un « assistant » dans la
// session de l'utilisateur ; le serveur PadRemote lui transmet les événements clavier/souris
// par un canal nommé (\\.\pipe\PadRemoteLock).
//
// Sécurité : l'assistant n'agit QUE si la session est verrouillée ET que le bureau actif est
// « Winlogon » (écran de verrouillage). Les fenêtres d'autorisation administrateur (UAC),
// qui s'affichent session déverrouillée, sont toujours refusées.
//
// Compilation (fait par Installer_deverrouillage.bat) :
//   csc /target:exe /platform:x64 /r:System.ServiceProcess.dll /r:System.Core.dll PadRemoteLock.cs

using System;
using System.Collections.Concurrent;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Text;
using System.Threading;

namespace PadRemoteLock
{
    static class Program
    {
        static void Main(string[] args)
        {
            if (args.Length > 0 && args[0] == "helper")
            {
                Helper.Run();
                return;
            }
            ServiceBase.Run(new LockService());
        }
    }

    // ------------------------------------------------------------------ service (session 0)

    class LockService : ServiceBase
    {
        Thread worker;
        volatile bool stopping;
        int helperPid = -1;
        uint helperSession = 0xFFFFFFFF;

        public LockService()
        {
            ServiceName = "PadRemoteLock";
            CanStop = true;
        }

        protected override void OnStart(string[] args)
        {
            worker = new Thread(Loop);
            worker.IsBackground = true;
            worker.Start();
        }

        protected override void OnStop()
        {
            stopping = true;
            KillHelper();
        }

        void Loop()
        {
            while (!stopping)
            {
                try
                {
                    uint session = Native.WTSGetActiveConsoleSessionId();
                    if (session != 0xFFFFFFFF && (!HelperAlive() || session != helperSession))
                    {
                        KillHelper();
                        helperPid = Launch(session);
                        helperSession = session;
                    }
                }
                catch (Exception)
                {
                }
                Thread.Sleep(2000);
            }
        }

        bool HelperAlive()
        {
            if (helperPid <= 0) return false;
            try
            {
                return !Process.GetProcessById(helperPid).HasExited;
            }
            catch (Exception)
            {
                return false;
            }
        }

        void KillHelper()
        {
            try
            {
                if (helperPid > 0) Process.GetProcessById(helperPid).Kill();
            }
            catch (Exception)
            {
            }
            helperPid = -1;
        }

        // Lance « PadRemoteLock.exe helper » dans la session de l'utilisateur, avec le compte Système.
        static int Launch(uint session)
        {
            IntPtr token = IntPtr.Zero, dup = IntPtr.Zero;
            try
            {
                if (!Native.OpenProcessToken(Native.GetCurrentProcess(), Native.TOKEN_ALL_ACCESS, out token)) return -1;
                if (!Native.DuplicateTokenEx(token, Native.MAXIMUM_ALLOWED, IntPtr.Zero, 2, 1, out dup)) return -1;
                if (!Native.SetTokenInformation(dup, 12, ref session, 4)) return -1; // TokenSessionId
                var si = new Native.STARTUPINFO();
                si.cb = Marshal.SizeOf(typeof(Native.STARTUPINFO));
                si.lpDesktop = "winsta0\\default";
                Native.PROCESS_INFORMATION pi;
                string exe = Process.GetCurrentProcess().MainModule.FileName;
                var cmd = new StringBuilder("\"" + exe + "\" helper");
                if (!Native.CreateProcessAsUser(dup, null, cmd, IntPtr.Zero, IntPtr.Zero, false,
                        Native.CREATE_NO_WINDOW, IntPtr.Zero, Path.GetDirectoryName(exe), ref si, out pi))
                    return -1;
                Native.CloseHandle(pi.hThread);
                Native.CloseHandle(pi.hProcess);
                return pi.dwProcessId;
            }
            finally
            {
                if (dup != IntPtr.Zero) Native.CloseHandle(dup);
                if (token != IntPtr.Zero) Native.CloseHandle(token);
            }
        }
    }

    // -------------------------------------------------- assistant (session de l'utilisateur)

    static class Helper
    {
        const int MaxInputs = 512;
        static readonly int InputSize = Native.InputSize();
        static readonly BlockingCollection<byte[]> queue = new BlockingCollection<byte[]>(256);
        static uint session;
        static IntPtr currentDesktop = IntPtr.Zero;

        public static void Run()
        {
            Native.ProcessIdToSessionId((uint)Process.GetCurrentProcess().Id, out session);
            var injector = new Thread(InjectLoop);
            injector.IsBackground = true;
            injector.Start();
            while (true)
            {
                try
                {
                    using (var pipe = CreatePipe())
                    {
                        pipe.WaitForConnection();
                        Serve(pipe);
                    }
                }
                catch (Exception)
                {
                    Thread.Sleep(500);
                }
            }
        }

        static NamedPipeServerStream CreatePipe()
        {
            var security = new PipeSecurity();
            security.AddAccessRule(new PipeAccessRule(
                new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null),
                PipeAccessRights.FullControl, AccessControlType.Allow));
            security.AddAccessRule(new PipeAccessRule(
                new SecurityIdentifier(WellKnownSidType.InteractiveSid, null),
                PipeAccessRights.ReadWrite, AccessControlType.Allow));
            return new NamedPipeServerStream("PadRemoteLock", PipeDirection.InOut, 1,
                PipeTransmissionMode.Byte, PipeOptions.None, 65536, 65536, security);
        }

        // Trames : [longueur u32][événements INPUT bruts]
        static void Serve(Stream pipe)
        {
            var header = new byte[4];
            while (ReadExactly(pipe, header, 4))
            {
                int length = BitConverter.ToInt32(header, 0);
                if (length <= 0 || length > MaxInputs * InputSize || length % InputSize != 0) return;
                var payload = new byte[length];
                if (!ReadExactly(pipe, payload, length)) return;
                if (!Valid(payload)) continue;
                queue.TryAdd(payload);
            }
        }

        static bool ReadExactly(Stream s, byte[] buffer, int count)
        {
            int read = 0;
            while (read < count)
            {
                int n = s.Read(buffer, read, count - read);
                if (n <= 0) return false;
                read += n;
            }
            return true;
        }

        // Seulement des événements souris (0) ou clavier (1).
        static bool Valid(byte[] payload)
        {
            for (int i = 0; i < payload.Length; i += InputSize)
            {
                int type = BitConverter.ToInt32(payload, i);
                if (type != 0 && type != 1) return false;
            }
            return true;
        }

        static void InjectLoop()
        {
            Log("Assistant démarré dans la session " + session + ".");
            foreach (var payload in queue.GetConsumingEnumerable())
            {
                try
                {
                    if (!SessionLocked())
                    {
                        Log("Refusé : la session n'est pas verrouillée.");
                        continue;
                    }
                    string desktop;
                    int error;
                    if (!AttachToInputDesktop(out desktop, out error))
                    {
                        Log("Refusé : bureau actif « " + desktop + " » (attendu : Winlogon), erreur " + error + ".");
                        continue;
                    }
                    uint count = (uint)(payload.Length / InputSize);
                    uint sent;
                    GCHandle handle = GCHandle.Alloc(payload, GCHandleType.Pinned);
                    try
                    {
                        sent = Native.SendInput(count, handle.AddrOfPinnedObject(), InputSize);
                    }
                    finally
                    {
                        handle.Free();
                    }
                    if (sent == count)
                        Log("Écran de verrouillage : clavier/souris transmis.");
                    else
                        Log("SendInput a échoué (" + sent + "/" + count + ", erreur " + Marshal.GetLastWin32Error() + ").");
                }
                catch (Exception e)
                {
                    Log("Erreur : " + e.Message);
                }
            }
        }

        // Journal de diagnostic (dossier du service, modifiable seulement par le compte Système / les admins).
        static readonly string LogPath = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "lock.log");
        static string lastLog = "";

        static void Log(string message)
        {
            if (message == lastLog) return; // pas de répétition
            lastLog = message;
            try
            {
                var info = new FileInfo(LogPath);
                if (info.Exists && info.Length > 256 * 1024) info.Delete();
                File.AppendAllText(LogPath, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss ") + message + Environment.NewLine);
            }
            catch (Exception)
            {
            }
        }

        static bool SessionLocked()
        {
            IntPtr buffer;
            int bytes;
            if (!Native.WTSQuerySessionInformation(IntPtr.Zero, session, 25, out buffer, out bytes)) return false;
            try
            {
                // WTSINFOEXW : Level (0), SessionId (8), SessionState (12), SessionFlags (16)
                if (bytes < 20 || Marshal.ReadInt32(buffer, 0) != 1) return false;
                return Marshal.ReadInt32(buffer, 16) == 0; // WTS_SESSIONSTATE_LOCK
            }
            finally
            {
                Native.WTSFreeMemory(buffer);
            }
        }

        // Le fil d'injection doit être rattaché au bureau actif, qui doit être l'écran de verrouillage.
        static bool AttachToInputDesktop(out string name, out int error)
        {
            name = "?";
            error = 0;
            IntPtr desk = Native.OpenInputDesktop(0, false, Native.GENERIC_ALL);
            if (desk == IntPtr.Zero)
            {
                error = Marshal.GetLastWin32Error();
                return false;
            }
            name = DesktopName(desk);
            if (!string.Equals(name, "Winlogon", StringComparison.OrdinalIgnoreCase))
            {
                Native.CloseDesktop(desk);
                return false;
            }
            if (!Native.SetThreadDesktop(desk))
            {
                error = Marshal.GetLastWin32Error();
                Native.CloseDesktop(desk);
                return false;
            }
            if (currentDesktop != IntPtr.Zero && currentDesktop != desk) Native.CloseDesktop(currentDesktop);
            currentDesktop = desk;
            return true;
        }

        static string DesktopName(IntPtr desk)
        {
            var buffer = new byte[256];
            int needed;
            if (!Native.GetUserObjectInformation(desk, 2, buffer, buffer.Length, out needed)) return "";
            return Encoding.Unicode.GetString(buffer, 0, Math.Max(0, Math.Min(needed, buffer.Length) - 2));
        }
    }

    // ----------------------------------------------------------------------------- Win32

    static class Native
    {
        public const uint TOKEN_ALL_ACCESS = 0xF01FF;
        public const uint MAXIMUM_ALLOWED = 0x02000000;
        public const uint CREATE_NO_WINDOW = 0x08000000;
        public const uint GENERIC_ALL = 0x10000000;

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        public struct STARTUPINFO
        {
            public int cb;
            public string lpReserved;
            public string lpDesktop;
            public string lpTitle;
            public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
            public short wShowWindow, cbReserved2;
            public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct PROCESS_INFORMATION
        {
            public IntPtr hProcess;
            public IntPtr hThread;
            public int dwProcessId;
            public int dwThreadId;
        }

        // Taille d'une structure INPUT (40 octets en 64 bits).
        [StructLayout(LayoutKind.Sequential)]
        struct MOUSEINPUT
        {
            public int dx, dy;
            public uint mouseData, dwFlags, time;
            public IntPtr dwExtraInfo;
        }

        [StructLayout(LayoutKind.Sequential)]
        struct INPUT
        {
            public uint type;
            public MOUSEINPUT mi;
        }

        public static int InputSize()
        {
            return Marshal.SizeOf(typeof(INPUT));
        }

        [DllImport("kernel32.dll")] public static extern IntPtr GetCurrentProcess();
        [DllImport("kernel32.dll")] public static extern uint WTSGetActiveConsoleSessionId();
        [DllImport("kernel32.dll", SetLastError = true)] public static extern bool CloseHandle(IntPtr h);
        [DllImport("kernel32.dll")] public static extern bool ProcessIdToSessionId(uint pid, out uint session);

        [DllImport("advapi32.dll", SetLastError = true)]
        public static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);

        [DllImport("advapi32.dll", SetLastError = true)]
        public static extern bool DuplicateTokenEx(IntPtr token, uint access, IntPtr attributes,
            int impersonationLevel, int tokenType, out IntPtr newToken);

        [DllImport("advapi32.dll", SetLastError = true)]
        public static extern bool SetTokenInformation(IntPtr token, int infoClass, ref uint info, int length);

        [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        public static extern bool CreateProcessAsUser(IntPtr token, string application, StringBuilder commandLine,
            IntPtr processAttributes, IntPtr threadAttributes, bool inheritHandles, uint creationFlags,
            IntPtr environment, string currentDirectory, ref STARTUPINFO startupInfo, out PROCESS_INFORMATION info);

        // Versions « W » (Unicode) explicites : sans cela .NET appelle la version ANSI.
        [DllImport("wtsapi32.dll", SetLastError = true, EntryPoint = "WTSQuerySessionInformationW")]
        public static extern bool WTSQuerySessionInformation(IntPtr server, uint session, int infoClass,
            out IntPtr buffer, out int bytes);

        [DllImport("wtsapi32.dll")] public static extern void WTSFreeMemory(IntPtr memory);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);

        [DllImport("user32.dll", SetLastError = true)] public static extern bool SetThreadDesktop(IntPtr desk);
        [DllImport("user32.dll", SetLastError = true)] public static extern bool CloseDesktop(IntPtr desk);

        [DllImport("user32.dll", SetLastError = true, EntryPoint = "GetUserObjectInformationW")]
        public static extern bool GetUserObjectInformation(IntPtr obj, int index, byte[] info, int length, out int needed);

        [DllImport("user32.dll", SetLastError = true)]
        public static extern uint SendInput(uint count, IntPtr inputs, int size);
    }
}
