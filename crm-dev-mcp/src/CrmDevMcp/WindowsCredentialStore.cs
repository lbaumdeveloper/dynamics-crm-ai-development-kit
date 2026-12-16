using System.Net;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace CrmDevMcp;

/// <summary>Reads generic credentials of the current user from Windows Credential Manager.</summary>
[SupportedOSPlatform("windows")]
internal static partial class WindowsCredentialStore
{
    private const int GenericCredential = 1;

    [StructLayout(LayoutKind.Sequential)]
    private struct NativeCredential
    {
        public int Flags;
        public int Type;
        public IntPtr TargetName;
        public IntPtr Comment;
        public long LastWritten;
        public int CredentialBlobSize;
        public IntPtr CredentialBlob;
        public int Persist;
        public int AttributeCount;
        public IntPtr Attributes;
        public IntPtr TargetAlias;
        public IntPtr UserName;
    }

    [LibraryImport("advapi32.dll", EntryPoint = "CredReadW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool CredRead(string target, int type, int flags, out IntPtr credential);

    [LibraryImport("advapi32.dll")]
    private static partial void CredFree(IntPtr buffer);

    /// <summary>Returns the credential stored under <paramref name="target"/>, or null if none exists. DOMAIN\user names are split into domain and user.</summary>
    public static NetworkCredential? Read(string target)
    {
        if (!CredRead(target, GenericCredential, 0, out var pointer))
        {
            return null;
        }

        try
        {
            var native = Marshal.PtrToStructure<NativeCredential>(pointer);
            var userName = Marshal.PtrToStringUni(native.UserName) ?? string.Empty;
            var password = native.CredentialBlobSize > 0
                ? Marshal.PtrToStringUni(native.CredentialBlob, native.CredentialBlobSize / 2)
                : string.Empty;

            var separator = userName.IndexOf('\\', StringComparison.Ordinal);
            return separator > 0
                ? new NetworkCredential(userName[(separator + 1)..], password, userName[..separator])
                : new NetworkCredential(userName, password);
        }
        finally
        {
            CredFree(pointer);
        }
    }
}
