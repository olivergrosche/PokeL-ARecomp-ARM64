using LibHac;
using LibHac.Common.Keys;
using LibHac.Fs;
using LibHac.Fs.Fsa;
using LibHac.FsSystem;
using LibHac.Tools.Fs;
using LibHac.Tools.FsSystem;
using Path = System.IO.Path;

public static class GamePackage
{
    public static IFileSystem Open(KeySet keys, IStorage storage, out bool isXci)
    {
        Span<byte> magic = stackalloc byte[4];
        isXci = storage.Read(0x100, magic).IsSuccess() && magic.SequenceEqual("HEAD"u8);
        if (isXci)
        {
            var xci = new Xci(keys, storage);
            if (!xci.HasPartition(XciPartitionType.Secure)) throw new InvalidDataException("Missing secure partition");
            return xci.OpenPartition(XciPartitionType.Secure);
        }
        var pfs = new PartitionFileSystem();
        if (pfs.Initialize(storage).IsFailure()) throw new InvalidDataException("Not an NSP, NSZ, XCI or XCZ");
        return pfs;
    }

    public static IEnumerable<string> Contents(IFileSystem fs) =>
        fs.EnumerateEntries("/", "*").Select(e => e.FullPath).Where(p =>
            p.EndsWith(".nca", StringComparison.OrdinalIgnoreCase) || p.EndsWith(".ncz", StringComparison.OrdinalIgnoreCase));
}

// LibHac needs random access until the final patched RomFS has been read.
// Use unique temporary files under the staging directory, never the source.
sealed class ImportFiles : IDisposable
{
    readonly Stack<IDisposable> files = new();
    public T Keep<T>(T file) where T : IDisposable
    {
        files.Push(file);
        return file;
    }

    public IStorage Expand(Stream source, string directory, string name)
    {
        Directory.CreateDirectory(directory);
        var tmp = Keep(new FileStream(Path.Combine(directory, Path.GetRandomFileName()), FileMode.CreateNew,
                                      FileAccess.ReadWrite, FileShare.None, 65536, FileOptions.DeleteOnClose));
        if (!OperatingSystem.IsWindows()) File.Delete(tmp.Name); // also cleaned up on forced cancellation
        long last = 0;
        try
        {
            Ncz.Unpack(source, tmp, name, (done, total) =>
            {
                if (done - last < (16 << 20) && done != total) return;
                last = done;
                Console.WriteLine($"progress {done} {total}");
            });
        }
        catch (Exception ex) when (ex is InvalidDataException or EndOfStreamException or ZstdSharp.ZstdException)
        {
            throw new InvalidDataException($"{name} is damaged or incomplete ({ex.Message})", ex);
        }
        tmp.Position = 0;
        return Keep(new StreamStorage(tmp, true));
    }

    public void Dispose()
    {
        while (files.TryPop(out var file)) file.Dispose();
    }
}
